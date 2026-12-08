import 'package:beadline/models/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('video cache defaults', () {
    final settings = AppSettings.defaults();
    expect(settings.videoCacheEnabled, isTrue);
    expect(settings.videoCacheAuto, isFalse);
    expect(settings.videoCacheMaxBytes, 2147483648);
    expect(settings.videoCacheMaxHeight, 0);
    expect(settings.videoCacheCodec, 'avc');
    expect(settings.videoCachePreRenderNextCount, 0);
    expect(settings.videoCachePreRenderPrefixSeconds, 20);
  });

  test('video cache settings survive a JSON round trip', () {
    final settings = AppSettings.defaults().copyWith(
      videoCacheEnabled: false,
      videoCacheAuto: true,
      videoCacheMaxBytes: 1234,
      videoCacheMaxHeight: 1080,
      videoCacheCodec: 'av1',
      videoCachePreRenderNextCount: 3,
      videoCachePreRenderPrefixSeconds: 30,
    );
    final back = AppSettings.fromJson(settings.toJson());
    expect(back.videoCacheEnabled, isFalse);
    expect(back.videoCacheAuto, isTrue);
    expect(back.videoCacheMaxBytes, 1234);
    expect(back.videoCacheMaxHeight, 1080);
    expect(back.videoCacheCodec, 'av1');
    expect(back.videoCachePreRenderNextCount, 3);
    expect(back.videoCachePreRenderPrefixSeconds, 30);
  });
}
