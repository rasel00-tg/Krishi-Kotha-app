import 'package:flutter/foundation.dart' show kIsWeb;

/// কৃষি কথা (Krishi Kotha) – কেন্দ্রীয় ও সিকিউর API কনফিগারেশন।
/// UI বা স্ক্রিন ফাইলে কোনো API Key বা এন্ডপয়েন্ট হার্ডকোড না রেখে এখানে কেন্দ্রীয়ভাবে রাখা হয়েছে।
/// বিল্ডের সময় `--dart-define=WEATHER_API_KEY=...` দিয়ে Key ওভাররাইড করা যাবে।
class ApiConfig {
  ApiConfig._();

  static const String weatherApiKey = String.fromEnvironment(
    'WEATHER_API_KEY',
    defaultValue: '689052eda359281e3e2daff40d3dc623',
  );

  static const String weatherApiBaseUrl =
      'https://api.weatherapi.com/v1/forecast.json';

  static const String nominatimBaseUrl =
      'https://nominatim.openstreetmap.org/reverse';

  /// Web-এ CORS preflight ব্লক এড়াতে কাস্টম User-Agent শুধুমাত্র নন-ওয়েব (APK/Mobile) প্ল্যাটফর্মে পাঠানো হয়
  static Map<String, String>? get nominatimHeaders => kIsWeb
      ? null
      : const {
          'User-Agent': 'KrishiKothaApp/1.0',
          'Accept-Language': 'bn',
        };

  /// WeatherAPI.com ৫ দিনের পূর্বাভাস ও রিয়েল-টাইম অ্যালার্ট এন্ডপয়েন্ট
  static Uri weatherForecastUri(double latitude, double longitude) {
    return Uri.parse(
      '$weatherApiBaseUrl?key=$weatherApiKey&q=$latitude,$longitude&days=5&aqi=no&alerts=yes&lang=bn',
    );
  }

  /// Nominatim OpenStreetMap Reverse Geocoding এন্ডপয়েন্ট (বাংলা ফরম্যাট)
  static Uri nominatimReverseUri(double latitude, double longitude) {
    return Uri.parse(
      '$nominatimBaseUrl?lat=$latitude&lon=$longitude&format=jsonv2&addressdetails=1&zoom=18&accept-language=bn',
    );
  }
}
