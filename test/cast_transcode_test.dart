import 'dart:io';

import 'package:beadline/player/cast_transcode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CastTranscodeKit.buildArgs', () {
    test('produces the receiver-friendly HLS pipeline with MediaCodec', () {
      final sep = Platform.pathSeparator;
      final args = CastTranscodeKit.buildArgs(
        source: '/sdcard/video.mp4',
        outDir: '/data/user/0/com.example.beadline/cache/hls',
      );
      expect(args.take(4), ['-hide_banner', '-loglevel', 'warning', '-y']);
      expect(args, containsAllInOrder([
        '-i',
        '/sdcard/video.mp4',
        '-map',
        '0:v:0',
        '-map',
        '0:a:0?',
        '-sn',
        '-dn',
        '-vf',
        'scale=-2:min(1080\\,ih)',
        '-r',
        '30',
        '-g',
        '60',
        '-sc_threshold',
        '0',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
        '-ac',
        '2',
        '-c:v',
        'h264_mediacodec',
        '-b:v',
        '8M',
        '-maxrate',
        '10M',
        '-bufsize',
        '16M',
        '-f',
        'hls',
        '-hls_time',
        '4',
        '-hls_list_size',
        '0',
        '-hls_flags',
        'independent_segments+temp_file',
        '-hls_segment_filename',
        '/data/user/0/com.example.beadline/cache/hls${sep}seg_%05d.ts',
        '/data/user/0/com.example.beadline/cache/hls${sep}index.m3u8',
      ]));
      // Output options must precede the output URL.
      expect(args.last, endsWith('index.m3u8'));
      // No VOD playlist type: the receiver polls the growing playlist.
      expect(args, isNot(contains('-hls_playlist_type')));
    });

    test('libx264 fallback uses software encoder args', () {
      final args = CastTranscodeKit.buildArgs(
        source: 's.mp4',
        outDir: 'o',
        useMediaCodec: false,
      );
      expect(args, containsAllInOrder([
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '23',
      ]));
      expect(args, isNot(contains('h264_mediacodec')));
    });

    test('burns ASS with filtergraph-escaped absolute path', () {
      final sep = Platform.pathSeparator;
      final args = CastTranscodeKit.buildArgs(
        source: 's.mp4',
        outDir: 'o',
        assPath: '${sep}data${sep}dir with space${sep}lyrics.ass',
      );
      final vf = args[args.indexOf('-vf') + 1];
      // Absolute path inside the filtergraph: separators backslash-escaped
      // so the filtergraph parser keeps it a single token.
      expect(vf, startsWith('scale=-2:min(1080\\,ih),ass='));
      expect(vf, isNot(contains(':lyrics.ass')));
    });

    test('seek restart adds -ss before -i and -copyts after', () {
      final args = CastTranscodeKit.buildArgs(
        source: 's.mp4',
        outDir: 'o',
        startSeconds: 12.5,
      );
      expect(args.indexOf('-ss'), lessThan(args.indexOf('-i')));
      expect(args[args.indexOf('-i') + 1], 's.mp4');
      expect(args.indexOf('-copyts'), greaterThan(args.indexOf('-i')));
    });

    test('audio remap adds a second -i with its own -ss and maps 1:a:0?', () {
      final args = CastTranscodeKit.buildArgs(
        source: '/sdcard/video.mp4',
        outDir: 'o',
        audioSource: '/sdcard/accomp.mp3',
        startSeconds: 12.5,
      );
      // Input seek applies per input: both -ss before each -i, audio after.
      expect(args, containsAllInOrder([
        '-ss',
        '12.500',
        '-i',
        '/sdcard/video.mp4',
        '-ss',
        '12.500',
        '-i',
        '/sdcard/accomp.mp3',
        '-copyts',
      ]));
      // The remapped audio replaces the video's own track.
      expect(args, containsAllInOrder(['-map', '0:v:0', '-map', '1:a:0?']));
      expect(args, isNot(contains('0:a:0?')));
    });

    test('audio remap without a seek keeps a single -ss and 1:a:0?', () {
      final args = CastTranscodeKit.buildArgs(
        source: 's.mp4',
        outDir: 'o',
        audioSource: 'a.mp3',
      );
      expect(args, containsAllInOrder([
        '-i',
        's.mp4',
        '-i',
        'a.mp3',
        '-map',
        '0:v:0',
        '-map',
        '1:a:0?',
      ]));
      expect(args, isNot(contains('-ss')));
      expect(args, isNot(contains('-copyts')));
    });

    test('audio remap keeps the ASS burn and HLS pipeline intact', () {
      final args = CastTranscodeKit.buildArgs(
        source: 's.mp4',
        outDir: 'o',
        assPath: '${Platform.pathSeparator}data${Platform.pathSeparator}l.ass',
        audioSource: 'a.mp3',
      );
      expect(args, containsAllInOrder([
        '-i',
        'a.mp3',
        '-map',
        '1:a:0?',
        '-sn',
        '-dn',
      ]));
      final vf = args[args.indexOf('-vf') + 1];
      expect(vf, startsWith('scale=-2:min(1080\\,ih),ass='));
      expect(args, containsAllInOrder(['-f', 'hls', '-hls_time', '4']));
      expect(args.last, endsWith('index.m3u8'));
    });
  });

  group('CastTranscodeKit playlist helpers', () {
    test('needsTranscode mirrors the Rust rule (AV1 only)', () {
      expect(CastTranscodeKit.needsTranscode('av1'), isTrue);
      expect(CastTranscodeKit.needsTranscode('AV1'), isTrue);
      expect(CastTranscodeKit.needsTranscode('h264'), isFalse);
      expect(CastTranscodeKit.needsTranscode('hevc'), isFalse);
    });

    test('generatedSeconds sums EXTINF durations', () {
      final dir = Directory.systemTemp.createTempSync('beadline_hls_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}${Platform.pathSeparator}index.m3u8').writeAsStringSync(
        '#EXTM3U\n'
        '#EXT-X-VERSION:3\n'
        '#EXTINF:4.008333,\n'
        'seg_00000.ts\n'
        '#EXTINF:4.008333,\n'
        'seg_00001.ts\n'
        '#EXTINF:2.008333,\n'
        'seg_00002.ts\n'
        '#EXT-X-ENDLIST\n',
      );
      expect(CastTranscodeKit.generatedSeconds(dir.path),
          closeTo(10.025, 0.001));
    });

    test('generatedSeconds is 0 without a playlist', () {
      final dir = Directory.systemTemp.createTempSync('beadline_hls_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(CastTranscodeKit.generatedSeconds(dir.path), 0);
    });

    test('waitReady succeeds once playlist and segment exist', () async {
      final dir = Directory.systemTemp.createTempSync('beadline_hls_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final sep = Platform.pathSeparator;
      final playlist = File('${dir.path}${sep}index.m3u8');
      File('${dir.path}${sep}seg_00000.ts').writeAsStringSync('x');

      expect(await CastTranscodeKit.waitReady(dir.path,
          timeout: const Duration(milliseconds: 500)), isFalse);

      playlist.writeAsStringSync('#EXTM3U\n#EXTINF:4.0,\nseg_00000.ts\n');
      expect(await CastTranscodeKit.waitReady(dir.path,
          timeout: const Duration(seconds: 2)), isTrue);
    });

    test('waitReady fails on timeout with no output', () async {
      final dir = Directory.systemTemp.createTempSync('beadline_hls_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(await CastTranscodeKit.waitReady(dir.path,
          timeout: const Duration(milliseconds: 500)), isFalse);
    });

    test('empty segment (zero frames produced) is not usable output', () async {
      final dir = Directory.systemTemp.createTempSync('beadline_hls_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final sep = Platform.pathSeparator;
      File('${dir.path}${sep}index.m3u8')
          .writeAsStringSync('#EXTM3U\n#EXTINF:0.000000,\nseg_00000.ts\n');
      File('${dir.path}${sep}seg_00000.ts').writeAsStringSync('');
      expect(await CastTranscodeKit.waitReady(dir.path,
          timeout: const Duration(milliseconds: 500)), isFalse,
          reason: 'a finalized 0-byte segment means the encoder yielded '
              'no frames (e.g. dud MediaCodec session)');

      File('${dir.path}${sep}seg_00000.ts').writeAsStringSync('x');
      expect(await CastTranscodeKit.waitReady(dir.path,
          timeout: const Duration(seconds: 1)), isFalse,
          reason: 'a non-empty file with EXTINF:0 is still a zero-duration '
              'segment: the session produced no frames');
    });

    test('zero-duration playlist is rejected even with non-empty segment',
        () async {
      final dir = Directory.systemTemp.createTempSync('beadline_hls_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final sep = Platform.pathSeparator;
      File('${dir.path}${sep}index.m3u8')
          .writeAsStringSync('#EXTM3U\n#EXTINF:0.000000,\nseg_00000.ts\n');
      File('${dir.path}${sep}seg_00000.ts')
          .writeAsBytesSync(List.filled(188, 0));
      expect(await CastTranscodeKit.waitReady(dir.path,
          timeout: const Duration(milliseconds: 500)), isFalse,
          reason: 'a finalized zero-duration segment is not usable output');

      File('${dir.path}${sep}index.m3u8')
          .writeAsStringSync('#EXTM3U\n#EXTINF:4.008333,\nseg_00000.ts\n');
      expect(await CastTranscodeKit.waitReady(dir.path,
          timeout: const Duration(seconds: 1)), isTrue);
    });
  });
}
