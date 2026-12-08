import 'package:freezed_annotation/freezed_annotation.dart';

part 'online_provider_config.freezed.dart';
part 'online_provider_config.g.dart';

/// Configuration for an online source provider
@freezed
abstract class OnlineProviderConfig with _$OnlineProviderConfig {
  const factory OnlineProviderConfig({
    required String providerId,
    required String displayName,
    required String baseUrl,
    @Default(true) bool enabled,
    String? apiKey,
    @Default({}) Map<String, String> customHeaders,
    @Default(10) int timeout,
  }) = _OnlineProviderConfig;

  factory OnlineProviderConfig.fromJson(Map<String, dynamic> json) =>
      _$OnlineProviderConfigFromJson(json);
}

/// Result from online source search
@freezed
abstract class OnlineSourceResult with _$OnlineSourceResult {
  const factory OnlineSourceResult({
    required String id,
    required String title,
    required String platform,
    required String url,
    String? artist,
    String? album,
    int? duration,
    String? thumbnailUrl,
    String? description,
  }) = _OnlineSourceResult;

  factory OnlineSourceResult.fromJson(Map<String, dynamic> json) =>
      _$OnlineSourceResultFromJson(json);
}
