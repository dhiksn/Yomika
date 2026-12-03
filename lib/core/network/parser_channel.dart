import 'api_client.dart';
export 'api_client.dart';

/// Compatibility wrapper for [ApiClient] so all existing references to [ParserChannel]
/// automatically use the REST API client.
class ParserChannel extends ApiClient {
  ParserChannel({super.baseUrl, super.customDio});

  static Future<void> setDohConfig(String provider, {String? customUrl}) =>
      ApiClient.setDohConfig(provider, customUrl: customUrl);
}
