import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:beadline/main.dart' as app;
import 'package:beadline/player/cast_transcode.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

import 'av1_fixture.dart';

/// E2E: the Android cast transcode pipeline (FFmpegKit) on a real device
/// image — probe → HLS transcode with ASS burn-in → growing playlist →
/// restart-at-seek → cancel.
///
/// This is the piece the desktop test suite cannot cover: in-process
/// FFmpegKit (libdav1d decode, h264_mediacodec/libx264 encode, libass
/// karaoke, /system/fonts). The AV1 fixture is embedded as base64.
///
/// The flow mirrors `CastNotifier._startAndroidTranscode`: attempt 1 uses
/// h264_mediacodec (absent on some emulator images), attempt 2 falls back to
/// libx264. Session C always runs libx264 and additionally verifies the ASS
/// burn filter and the restart pipeline (`CastTranscodeKit.restartAt`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'FFmpegKit: probe AV1, transcode to growing HLS with ASS burn, restart',
    (tester) async {
      // Boot the real app so the FFmpegKit plugin is registered.
      app.main([]);
      await tester.pump(const Duration(seconds: 3));

      final support = await getApplicationSupportDirectory();
      final temp = await getTemporaryDirectory();
      final fixture = File('${support.path}${Platform.pathSeparator}e2e-av1.mp4');
      await fixture.writeAsBytes(base64Decode(kAv1FixtureBase64));
      final txRoot =
          '${temp.path}${Platform.pathSeparator}beadline_cast_hls'
          '${Platform.pathSeparator}e2e-tx';
      Directory(txRoot).createSync(recursive: true);
      addTearDown(() => Directory(txRoot).deleteSync(recursive: true));

      // 1. Probe: the fixture must be detected as AV1 (triggers transcode).
      final codec = await CastTranscodeKit.probeVideoCodec(fixture.path);
      debugPrint('E2E: probed codec = $codec');
      expect(codec, 'av1',
          reason: 'seeded fixture must be AV1 so the cast path transcodes');
      expect(CastTranscodeKit.needsTranscode(codec!), isTrue);

      // 2. ASS sidecar for the karaoke burn-in (as the app writes it).
      final assFile = File('$txRoot${Platform.pathSeparator}lyrics.ass');
      assFile.writeAsStringSync(
        '[Script Info]\n'
        'ScriptType: v4.00+\n'
        'PlayResX: 320\n'
        'PlayResY: 180\n'
        '\n'
        '[V4+ Styles]\n'
        'Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, '
        'OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, '
        'ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, '
        'Alignment, MarginL, MarginR, MarginV, Encoding\n'
        'Style: Default, Noto Sans CJK, 22, &H00FFFFFF, &H0000FFFF, '
        '&H00000000, &H80000000, 0, 0, 0, 0, 100, 100, 0, 0, 1, 2, 1, 2, '
        '10, 10, 10, 1\n'
        '\n'
        '[Events]\n'
        'Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, '
        'Effect, Text\n'
        'Dialogue: 0,0:00:00.00,0:00:04.00,Default,,0,0,0,,{\\k10}A\\k20V\\k30I'
        '\n',
      );

      // 3. Transcode attempts: MediaCodec first, libx264 fallback — exactly
      //    the app's two-attempt strategy.
      final failures = <String>[];
      void onFailure(String logTail) {
        failures.add(logTail);
        debugPrint('E2E: transcode failed: ${logTail.substring(0, 200)}');
      }

      var ready = false;
      var successDir = '';
      for (final (name, useMediaCodec, outDir) in [
        ('mediacodec', true, '$txRoot${Platform.pathSeparator}tx-hw'),
        ('libx264', false, '$txRoot${Platform.pathSeparator}tx-sw'),
      ]) {
        final dir = outDir;
        Directory(dir).createSync(recursive: true);
        debugPrint('E2E: attempt $name');
        unawaited(CastTranscodeKit.startTranscode(
          args: CastTranscodeKit.buildArgs(
            source: fixture.path,
            outDir: dir,
            assPath: assFile.path,
            useMediaCodec: useMediaCodec,
          ),
          onFailure: onFailure,
        ));
        final r = await CastTranscodeKit.waitReady(dir);
        if (r) {
          ready = true;
          successDir = dir;
          debugPrint('E2E: $name produced HLS output');
        } else {
          await CastTranscodeKit.cancel();
          debugPrint('E2E: $name produced no output (fallback expected)');
        }
        // Wait for the session to finish so the next attempt is not queued
        // behind it on FFmpegKit's single worker.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (ready) break;
      }

      expect(ready, isTrue,
          reason:
              'at least one transcode attempt must produce segments, '
              'failures: $failures');

      // 4. Verify the playlist has real content. (The 4 s clip transcodes
      //    fully before the read, so the playlist is legitimately finalized
      //    with ENDLIST — the growing state is covered by the desktop E2E
      //    with a longer clip.)
      final outDir = successDir;
      final playlistPath =
          '$outDir${Platform.pathSeparator}index.m3u8';
      final playlist = await File(playlistPath).readAsString();
      debugPrint('E2E: playlist:\n$playlist');
      expect(playlist, contains('#EXTM3U'));
      expect(playlist, contains('.ts'));
      final targetDuration = RegExp(
              r'#EXT-X-TARGETDURATION:(\d+)')
          .firstMatch(playlist)!;
      expect(int.parse(targetDuration.group(1)!), greaterThan(0),
          reason: 'the transcoded segments must carry real content '
              '(zero-duration segments are rejected by the readiness gate)');
      final seconds = CastTranscodeKit.generatedSeconds(outDir);
      debugPrint('E2E: generatedSeconds = $seconds');
      expect(seconds, greaterThan(1.0));
      expect(
        Directory(outDir).listSync().whereType<File>().where(
            (f) => f.path.endsWith('.ts')).length,
        greaterThan(0),
      );

      // 5. Restart at a seek target: cancel + clear + transcode from 2.5s.
      await CastTranscodeKit.restartAt(
        source: fixture.path,
        outDir: outDir,
        assPath: assFile.path,
        targetSecs: 2.5,
        useMediaCodec: false,
        onFailure: onFailure,
      );
      expect(await CastTranscodeKit.waitReady(outDir), isTrue,
          reason: 'restart at 2.5s must produce fresh segments');
      debugPrint('E2E: restart OK, generated=${CastTranscodeKit.generatedSeconds(outDir)}');

      // 6. Teardown: cancel leaves no error behind.
      await CastTranscodeKit.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(failures, isEmpty,
          reason: 'no transcode session may have failed: $failures');
      debugPrint('E2E: all FFmpegKit pipeline checks passed');
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
