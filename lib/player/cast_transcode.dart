import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';

/// Android cast transcoding via in-process FFmpegKit sessions.
///
/// Desktop casts transcode by spawning an `ffmpeg` binary from Rust
/// (`beadline-cast`). Android ships no such binary, so the same HLS pipeline
/// runs here against FFmpegKit's bundled full-GPL ffmpeg 8.1.2
/// (libdav1d decode, h264_mediacodec/libx264 encode, libass karaoke).
///
/// The produced HLS layout matches the desktop path exactly — a growing
/// MPEG-TS playlist (`index.m3u8` + `seg_%05d.ts`) in one dir — so the Rust
/// media server can serve it unchanged via `castStartExternalHls`.
class CastTranscodeKit {
  CastTranscodeKit._();

  /// Whether libass was pointed at the Android system fonts. Done once per
  /// process; failure is non-fatal (text still renders, fonts may fall back).
  static bool _fontsConfigured = false;

  /// Cache of probed codec names per source path (immutable inputs).
  static final Map<String, Future<String?>> _codecCache = {};

  /// Codecs the Cast receiver cannot decode (must be transcoded to H.264).
  /// Mirrors `needs_transcode` in `beadline-cast/src/transcode.rs`.
  static bool needsTranscode(String codec) => codec.toLowerCase() == 'av1';

  /// Probe the first video stream codec of a local media file, e.g. `"av1"`.
  /// Returns null when the file has no video stream or cannot be read.
  static Future<String?> probeVideoCodec(String path) {
    return _codecCache.putIfAbsent(path, () async {
      try {
        final session = await FFprobeKit.getMediaInformation(path);
        final streams = session.getMediaInformation()?.getStreams();
        if (streams != null) {
          for (final stream in streams) {
            if (stream.getType() == 'video') {
              return stream.getCodec();
            }
          }
        }
        return null;
      } catch (_) {
        return null;
      }
    });
  }

  /// Build the ffmpeg argument list for a receiver-friendly HLS transcode.
  ///
  /// Mirrors `build_command` in `beadline-cast/src/transcode.rs`:
  /// - AV1 decodes via libdav1d (FFmpegKit build has no CUVID), encodes with
  ///   `h264_mediacodec` (HW) — `libx264` is the fallback chosen by callers
  ///   when MediaCodec is unavailable (e.g. the emulator);
  /// - audio re-encoded to AAC 192k stereo;
  /// - MPEG-TS HLS with a **growing** playlist (`-hls_list_size 0`, no
  ///   `-hls_playlist_type vod`) — the receiver polls segments sequentially;
  /// - karaoke ASS burned into the frames via the `ass` filter when given;
  /// - [audioSource], when given, is a second input replacing the video's own
  ///   audio (`-map 1:a:0?`) — how playback settings such as accompaniment
  ///   mode reach the TV. The seek restart applies `-ss` to *both* inputs so
  ///   the (unaligned) audio file stays in sync with the video.
  ///
  /// `outDir` must exist; segment and playlist paths are absolute because
  /// FFmpegKit sessions have no working directory.
  static List<String> buildArgs({
    required String source,
    required String outDir,
    String? assPath,
    String? audioSource,
    double? startSeconds,
    bool useMediaCodec = true,
  }) {
    var vf = 'scale=-2:min(1080\\,ih)';
    if (assPath != null) {
      vf += ',ass=${_escapeFilterToken(assPath)}';
    }
    final args = <String>['-hide_banner', '-loglevel', 'warning', '-y'];
    // Input seek applies per input: with a remapped audio track both inputs
    // must start at the same target so the audio stays aligned with video.
    if (startSeconds != null) {
      args.addAll(['-ss', startSeconds.toStringAsFixed(3)]);
    }
    args.addAll(['-i', source]);
    if (audioSource != null) {
      if (startSeconds != null) {
        args.addAll(['-ss', startSeconds.toStringAsFixed(3)]);
      }
      args.addAll(['-i', audioSource]);
    }
    if (startSeconds != null) {
      args.add('-copyts');
    }
    if (audioSource != null) {
      args.addAll(['-map', '0:v:0', '-map', '1:a:0?', '-sn', '-dn']);
    } else {
      args.addAll(['-map', '0:v:0', '-map', '0:a:0?', '-sn', '-dn']);
    }
    args
      ..addAll(['-vf', vf])
      ..addAll(['-r', '30', '-g', '60', '-sc_threshold', '0'])
      ..addAll(['-c:a', 'aac', '-b:a', '192k', '-ac', '2'])
      ..addAll(<String>[
        '-c:v',
        if (useMediaCodec) 'h264_mediacodec' else 'libx264',
      ])
      ..addAll([
        if (useMediaCodec)
          ...const ['-b:v', '8M', '-maxrate', '10M', '-bufsize', '16M']
        else
          ...const ['-preset', 'veryfast', '-crf', '23'],
      ])
      ..addAll(const [
        '-f',
        'hls',
        '-hls_time',
        '4',
        '-hls_list_size',
        '0',
        '-hls_flags',
        'independent_segments+temp_file',
      ])
      ..addAll([
        '-hls_segment_filename',
        '$outDir${Platform.pathSeparator}seg_%05d.ts',
        '$outDir${Platform.pathSeparator}index.m3u8',
      ]);
    return args;
  }

  /// Escape a token for use inside an ffmpeg filtergraph option (same rules
  /// as `escape_filter_token` in `beadline-cast/src/transcode.rs`).
  static String _escapeFilterToken(String token) {
    final out = StringBuffer();
    for (final ch in token.split('')) {
      if (':,;[]\'\\'.contains(ch)) {
        out.write('\\');
      }
      out.write(ch);
    }
    return out.toString();
  }

  /// Start an asynchronous HLS transcode session.
  ///
  /// [onFailure] fires with the ffmpeg log tail when the session fails.
  /// Cancellation (a superseded session after a restart or teardown) is not
  /// an error and does not fire the callback.
  static Future<void> startTranscode({
    required List<String> args,
    required void Function(String logTail) onFailure,
  }) async {
    await _ensureFontConfig();
    await FFmpegKit.executeWithArgumentsAsync(
      args,
      (session) async {
        final rc = await session.getReturnCode();
        if (ReturnCode.isCancel(rc)) {
          // Superseded by a restart or teardown — expected, not an error.
          return;
        }
        if (ReturnCode.isSuccess(rc)) {
          return;
        }
        var logTail = '';
        try {
          logTail = (await session.getLogsAsString()).trim();
        } catch (_) {}
        onFailure(logTail);
      },
    );
  }

  /// True when [outDir] holds a playlist with real content and at least one
  /// segment.
  static Future<bool> hasSegments(String outDir) async {
    final playlist = File('$outDir${Platform.pathSeparator}index.m3u8');
    if (!playlist.existsSync()) return false;
    try {
      if (!playlist.readAsStringSync().contains('#EXTM3U')) return false;
    } catch (_) {
      return false;
    }
    final dir = Directory(outDir);
    if (!dir.existsSync()) return false;
    var hasNonEmptySegment = false;
    for (final e in dir.listSync()) {
      if (e is File && e.path.endsWith('.ts') && e.lengthSync() > 0) {
        hasNonEmptySegment = true;
        break;
      }
    }
    if (!hasNonEmptySegment) return false;
    // A segment with real content must have a real duration. A finalized
    // zero-duration segment (e.g. a dud MediaCodec session that yielded no
    // frames yet exited "success") is not usable output.
    return generatedSeconds(outDir) > 0;
  }

  /// Poll until the playlist and the first segment exist, or [timeout].
  static Future<bool> waitReady(
    String outDir, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await hasSegments(outDir)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return false;
  }

  /// Sum of `EXTINF` durations in the playlist (transcoded seconds so far).
  static double generatedSeconds(String outDir) {
    final playlist = File('$outDir${Platform.pathSeparator}index.m3u8');
    if (!playlist.existsSync()) return 0;
    var total = 0.0;
    try {
      for (final line in playlist.readAsLinesSync()) {
        if (line.startsWith('#EXTINF:')) {
          total +=
              double.tryParse(line.substring('#EXTINF:'.length).split(',').first) ??
                  0;
        }
      }
    } catch (_) {
      return 0;
    }
    return total;
  }

  /// Cancel the running FFmpegKit session (all of them — the app only ever
  /// runs one transcode at a time).
  static Future<void> cancel() async {
    try {
      await FFmpegKit.cancel();
    } catch (_) {}
  }

  /// Restart the transcode at [targetSecs] (fast input seek): cancels the
  /// current session, clears generated segments, and starts a fresh one —
  /// mirroring `HlsTranscoder::seek_to` in the desktop path. Keeps the
  /// [audioSource] remap (and ASS burn) so restarts don't change the audio.
  static Future<void> restartAt({
    required String source,
    required String outDir,
    String? assPath,
    String? audioSource,
    required double targetSecs,
    required bool useMediaCodec,
    required void Function(String logTail) onFailure,
  }) async {
    await cancel();
    // Let the cancelled session unwind before touching the output dir
    // (FFmpegKit executes sessions sequentially on one worker).
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final dir = Directory(outDir);
    if (dir.existsSync()) {
      for (final e in dir.listSync()) {
        if (e is File && e.path.endsWith('.ts')) {
          try {
            e.deleteSync();
          } catch (_) {}
        }
      }
    }
    await startTranscode(
      args: buildArgs(
        source: source,
        outDir: outDir,
        assPath: assPath,
        audioSource: audioSource,
        startSeconds: targetSecs,
        useMediaCodec: useMediaCodec,
      ),
      onFailure: onFailure,
    );
  }

  static Future<void> _ensureFontConfig() async {
    if (_fontsConfigured) return;
    try {
      await FFmpegKitConfig.setFontDirectoryList(['/system/fonts']);
    } catch (_) {
      // Non-fatal: libass still renders with fallback fonts.
    }
    _fontsConfigured = true;
  }
}
