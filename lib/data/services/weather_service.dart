import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/bangla_number_converter.dart';
import '../models/weather_info_model.dart';

class WeatherService {
  /// সর্বশেষ সফল API কলের টাইমস্ট্যাম্প (থ্রটলিং চেকিংয়ের জন্য)
  static DateTime? lastApiCallTime;

  /// OpenWeatherMap API Key loaded securely from .env
  static String get _apiKey {
    try {
      final key = dotenv.env['WEATHER_API_KEY'];
      if (key != null && key.trim().isNotEmpty) {
        return key.trim();
      }
    } catch (_) {}
    return '689052eda359281e3e2daff40d3dc623';
  }

  /// বাংলাদেশের ৬৪ জেলার প্রমিত ইংরেজি নাম ম্যাপিং (OpenWeatherMap ও Geocoding এর জন্য)
  static const Map<String, String> _districtEnglishMap = {
    'কক্সবাজার': "Cox's Bazar",
    'কিশোরগঞ্জ': 'Kishoreganj',
    'কুড়িগ্রাম': 'Kurigram',
    'কুষ্টিয়া': 'Kushtia',
    'কুমিল্লা': 'Comilla',
    'খাগড়াছড়ি': 'Khagrachhari',
    'খুলনা': 'Khulna',
    'গাইবান্ধা': 'Gaibandha',
    'গাজীপুর': 'Gazipur',
    'গোপালগঞ্জ': 'Gopalganj',
    'চট্টগ্রাম': 'Chittagong',
    'চুয়াডাঙ্গা': 'Chuadanga',
    'চাঁদপুর': 'Chandpur',
    'চাঁপাইনবাবগঞ্জ': 'Nawabganj',
    'জয়পুরহাট': 'Joypurhat',
    'জামালপুর': 'Jamalpur',
    'ঝালকাঠি': 'Jhalokati',
    'ঝিনাইদহ': 'Jhenaidah',
    'টাঙ্গাইল': 'Tangail',
    'ঠাকুরগাঁও': 'Thakurgaon',
    'ঢাকা': 'Dhaka',
    'দিনাজপুর': 'Dinajpur',
    'নওগাঁ': 'Naogaon',
    'নড়াইল': 'Narail',
    'নরসিংদী': 'Narsingdi',
    'নাটোর': 'Natore',
    'নারায়ণগঞ্জ': 'Narayanganj',
    'নীলফামারী': 'Nilphamari',
    'নেত্রকোণা': 'Netrokona',
    'নোয়াখালী': 'Noakhali',
    'পঞ্চগড়': 'Panchagarh',
    'পটুয়াখালী': 'Patuakhali',
    'পাবনা': 'Pabna',
    'পিরোজপুর': 'Pirojpur',
    'ফরিদপুর': 'Faridpur',
    'ফেনী': 'Feni',
    'বগুড়া': 'Bogra',
    'বরগুনা': 'Barguna',
    'বরিশাল': 'Barisal',
    'বাগেরহাট': 'Bagerhat',
    'বান্দরবান': 'Bandarban',
    'ব্রাহ্মণবাড়িয়া': 'Brahmanbaria',
    'ভোলা': 'Bhola',
    'ময়মনসিংহ': 'Mymensingh',
    'মাগুরা': 'Magura',
    'মাদারীপুর': 'Madaripur',
    'মানিকগঞ্জ': 'Manikganj',
    'মুন্সীগঞ্জ': 'Munshiganj',
    'মেহেরপুর': 'Meherpur',
    'মৌলভীবাজার': 'Moulvibazar',
    'যশোর': 'Jessore',
    'রংপুর': 'Rangpur',
    'রাঙ্গামাটি': 'Rangamati',
    'রাজবাড়ী': 'Rajbari',
    'রাজশাহী': 'Rajshahi',
    'লক্ষ্মীপুর': 'Lakshmipur',
    'লালমনিরহাট': 'Lalmonirhat',
    'শরীয়তপুর': 'Shariatpur',
    'শেরপুর': 'Sherpur',
    'সাতক্ষীরা': 'Satkhira',
    'সিরাজগঞ্জ': 'Sirajganj',
    'সিলেট': 'Sylhet',
    'সুনামগঞ্জ': 'Sunamganj',
    'হবিগঞ্জ': 'Habiganj',
  };

  /// বাংলাদেশের ৬৪ জেলার নিখুঁত Lat/Lon অক্ষাংশ ও দ্রাঘিমাংশ ম্যাপিং (Google Weather অ্যাকুরেসির জন্য)
  static const Map<String, ({double lat, double lon})> _districtCoordsMap = {
    'কক্সবাজার': (lat: 21.4272, lon: 92.0058),
    'কিশোরগঞ্জ': (lat: 24.4449, lon: 90.7766),
    'কুড়িগ্রাম': (lat: 25.8054, lon: 89.6362),
    'কুষ্টিয়া': (lat: 23.9013, lon: 89.1205),
    'কুমিল্লা': (lat: 23.4682, lon: 91.1788),
    'খাগড়াছড়ি': (lat: 23.1193, lon: 91.9847),
    'খুলনা': (lat: 22.8456, lon: 89.5403),
    'গাইবান্ধা': (lat: 25.3288, lon: 89.5281),
    'গাজীপুর': (lat: 23.9999, lon: 90.4203),
    'গোপালগঞ্জ': (lat: 23.0051, lon: 89.8266),
    'চট্টগ্রাম': (lat: 22.3569, lon: 91.7832),
    'চুয়াডাঙ্গা': (lat: 23.6402, lon: 88.8418),
    'চাঁদপুর': (lat: 23.2321, lon: 90.6631),
    'চাঁপাইনবাবগঞ্জ': (lat: 24.5965, lon: 88.2775),
    'জয়পুরহাট': (lat: 25.1015, lon: 89.0295),
    'জামালপুর': (lat: 24.9375, lon: 89.9378),
    'ঝালকাঠি': (lat: 22.6406, lon: 90.1987),
    'ঝিনাইদহ': (lat: 23.5448, lon: 89.1539),
    'টাঙ্গাইল': (lat: 24.2513, lon: 89.9167),
    'ঠাকুরগাঁও': (lat: 26.0337, lon: 88.4617),
    'ঢাকা': (lat: 23.8103, lon: 90.4125),
    'দিনাজপুর': (lat: 25.6217, lon: 88.6355),
    'নওগাঁ': (lat: 24.7936, lon: 88.9318),
    'নড়াইল': (lat: 23.1725, lon: 89.5127),
    'নরসিংদী': (lat: 23.9193, lon: 90.7202),
    'নাটোর': (lat: 24.4206, lon: 88.9324),
    'নারায়ণগঞ্জ': (lat: 23.6238, lon: 90.5000),
    'নীলফামারী': (lat: 25.9318, lon: 88.8560),
    'নেত্রকোণা': (lat: 24.8709, lon: 90.7279),
    'নোয়াখালী': (lat: 22.8696, lon: 91.0994),
    'পঞ্চগড়': (lat: 26.3411, lon: 88.5542),
    'পটুয়াখালী': (lat: 22.3596, lon: 90.3299),
    'পাবনা': (lat: 24.0064, lon: 89.2372),
    'পিরোজপুর': (lat: 22.5841, lon: 89.9720),
    'ফরিদপুর': (lat: 23.6071, lon: 89.8429),
    'ফেনী': (lat: 23.0159, lon: 91.3976),
    'বগুড়া': (lat: 24.8465, lon: 89.3777),
    'বরগুনা': (lat: 22.0953, lon: 90.1121),
    'বরিশাল': (lat: 22.7010, lon: 90.3535),
    'বাগেরহাট': (lat: 22.6516, lon: 89.7859),
    'বান্দরবান': (lat: 22.1953, lon: 92.2184),
    'ব্রাহ্মণবাড়িয়া': (lat: 23.9571, lon: 91.1119),
    'ভোলা': (lat: 22.6859, lon: 90.6481),
    'ময়মনসিংহ': (lat: 24.7471, lon: 90.4203),
    'মাগুরা': (lat: 23.4873, lon: 89.4199),
    'মাদারীপুর': (lat: 23.1641, lon: 90.1897),
    'মানিকগঞ্জ': (lat: 23.8644, lon: 90.0047),
    'মুন্সীগঞ্জ': (lat: 23.5422, lon: 90.5305),
    'মেহেরপুর': (lat: 23.7622, lon: 88.6318),
    'মৌলভীবাজার': (lat: 24.4829, lon: 91.7774),
    'যশোর': (lat: 23.1664, lon: 89.2182),
    'রংপুর': (lat: 25.7439, lon: 89.2752),
    'রাঙ্গামাটি': (lat: 22.7324, lon: 92.2985),
    'রাজবাড়ী': (lat: 23.7574, lon: 89.6445),
    'রাজশাহী': (lat: 24.3636, lon: 88.6241),
    'লক্ষ্মীপুর': (lat: 22.9425, lon: 90.8412),
    'লালমনিরহাট': (lat: 25.9923, lon: 89.2847),
    'শরীয়তপুর': (lat: 23.2423, lon: 90.3537),
    'শেরপুর': (lat: 25.0205, lon: 90.0153),
    'সাতক্ষীরা': (lat: 22.7185, lon: 89.0705),
    'সিরাজগঞ্জ': (lat: 24.4534, lon: 89.7008),
    'সিলেট': (lat: 24.8949, lon: 91.8687),
    'সুনামগঞ্জ': (lat: 25.0658, lon: 91.3950),
    'হবিগঞ্জ': (lat: 24.3749, lon: 91.4155),
  };

  /// আবহাওয়ার অবস্থাকে সহজবোধ্য বাংলায় রূপান্তর
  static String _translateCondition(String main, String desc) {
    final m = main.toLowerCase();
    final d = desc.toLowerCase();
    if (d.contains('thunderstorm') || m.contains('thunder')) return 'বজ্রসহ বৃষ্টি';
    if (d.contains('heavy rain')) return 'ভারী বৃষ্টি';
    if (d.contains('moderate rain')) return 'মাঝারি বৃষ্টি';
    if (d.contains('light rain') || d.contains('drizzle')) return 'হালকা বৃষ্টি';
    if (m.contains('rain')) return 'বৃষ্টি';
    if (d.contains('overcast')) return 'ঘন মেঘলা';
    if (d.contains('scattered clouds') || d.contains('broken clouds') || d.contains('few clouds')) return 'আংশিক মেঘলা';
    if (m.contains('cloud')) return 'মেঘলা';
    if (m.contains('clear')) return 'পরিষ্কার রোদ';
    if (m.contains('mist') || m.contains('fog') || m.contains('haze')) return 'কুয়াশাচ্ছন্ন';
    return 'পরিষ্কার আকাশ';
  }

  /// আবহাওয়ার আইকন কোড
  static String _getIconCode(String main) {
    final m = main.toLowerCase();
    if (m.contains('thunder')) return 'thunderstorm';
    if (m.contains('rain') || m.contains('drizzle')) return 'rain';
    if (m.contains('cloud')) return 'partly_cloudy';
    if (m.contains('clear')) return 'sunny';
    return 'sunny';
  }

  /// বাংলা বারের নাম রিটার্ন করে (ক্যালেন্ডার ডেট ডিফারেন্স ভিত্তিক নিখুঁত গণনা)
  static String _getBanglaDayName(DateTime targetDate, [DateTime? nowLocal]) {
    const weekdays = [
      'সোমবার',
      'মঙ্গলবার',
      'বুধবার',
      'বৃহস্পতিবার',
      'শুক্রবার',
      'শনিবার',
      'রবিবার',
    ];
    return weekdays[(targetDate.weekday - 1) % 7];
  }

  /// বাংলা মাসের সংক্ষিপ্ত নাম
  static String _getBanglaMonth(int month) {
    const months = [
      'জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
      'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'
    ];
    return months[(month - 1).clamp(0, 11)];
  }

  /// রিয়েল GPS Lat/Lon থেকে আসল গ্রাম ও থানা নির্ধারণ করার মেথড (Nominatim + BigDataCloud)
  static Future<String> reverseGeocodeVillageThana(double lat, double lon) async {
    const bannedWords = [
      'বিভাগ',
      'চট্টগ্রাম বিভাগ',
      'ঢাকা বিভাগ',
      'রাজশাহী বিভাগ',
      'খুলনা বিভাগ',
      'বরিশাল বিভাগ',
      'সিলেট বিভাগ',
      'রংপুর বিভাগ',
      'ময়মনসিংহ বিভাগ',
      'Chittagong',
      'Chattogram',
      'Dhaka',
      'চট্টগ্রাম শহর',
    ];

    String cleanName(String? n) {
      if (n == null) return '';
      return n
          .replaceAll('উপজেলা', '')
          .replaceAll('জেলা', '')
          .replaceAll('বিভাগ', '')
          .replaceAll('গ্রাম', '')
          .replaceAll('শহর', '')
          .trim();
    }

    bool isBanned(String n) {
      if (n.isEmpty) return true;
      return bannedWords.any((w) => n.contains(w) || w.contains(n));
    }

    // ১. Nominatim OpenStreetMap (গ্রাম ও থানা অগ্রাধিকার)
    try {
      final url = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lon&zoom=18&addressdetails=1&accept-language=bn',
      );
      final res = await http.get(url, headers: {
        'User-Agent': 'KrishiKothaApp/1.0',
      }).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final a = data['address'] as Map<String, dynamic>? ?? {};

        String part1 = (a['village'] ??
                a['hamlet'] ??
                a['neighbourhood'] ??
                a['suburb'] ??
                a['town'] ??
                a['locality'] ??
                a['marketplace'] ??
                a['commercial'] ??
                a['quarter'] ??
                '')
            .toString();

        String part2 = (a['county'] ??
                a['city_district'] ??
                a['municipality'] ??
                a['subdistrict'] ??
                a['upazila'] ??
                a['thana'] ??
                '')
            .toString();

        String dist = (a['state_district'] ??
                (a['city'] != null && !a['city'].toString().contains('বিভাগ')
                    ? a['city']
                    : ''))
            .toString();

        part1 = cleanName(part1);
        part2 = cleanName(part2);
        dist = cleanName(dist);

        if (part1.isNotEmpty && part2.isNotEmpty && part1 != part2 && !isBanned(part1) && !isBanned(part2)) {
          return '$part1, $part2';
        }
        if (part2.isNotEmpty && dist.isNotEmpty && part2 != dist && !isBanned(part2) && !isBanned(dist)) {
          return '$part2, $dist';
        }
        if (part1.isNotEmpty && dist.isNotEmpty && part1 != dist && !isBanned(part1) && !isBanned(dist)) {
          return '$part1, $dist';
        }
        if (part1.isNotEmpty && !isBanned(part1)) return part1;
        if (part2.isNotEmpty && !isBanned(part2)) return part2;
        if (dist.isNotEmpty && !isBanned(dist)) return dist;
      }
    } catch (_) {}

    // ২. BigDataCloud ব্যাকআপ
    try {
      final url = Uri.parse(
        'https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=$lat&longitude=$lon&localityLanguage=bn',
      );
      final res = await http.get(url).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final d2 = jsonDecode(res.body) as Map<String, dynamic>;
        String p1 = cleanName(d2['locality']?.toString());
        String p2 = cleanName(d2['city']?.toString());
        String thana = '';
        String district = '';
        final adminItems = d2['localityInfo']?['administrative'] as List<dynamic>? ?? [];
        for (final adm in adminItems) {
          final desc = adm['description']?.toString() ?? '';
          final name = adm['name']?.toString() ?? '';
          if (desc.contains('উপজেলা') || name.contains('উপজেলা')) thana = cleanName(name);
          if (desc.contains('জেলা') || name.contains('জেলা')) district = cleanName(name);
        }

        if (thana.isNotEmpty && district.isNotEmpty && thana != district && !isBanned(thana) && !isBanned(district)) {
          return '$thana, $district';
        }
        if (p1.isNotEmpty && thana.isNotEmpty && p1 != thana && !isBanned(p1) && !isBanned(thana)) {
          return '$p1, $thana';
        }
        if (p1.isNotEmpty && district.isNotEmpty && p1 != district && !isBanned(p1) && !isBanned(district)) {
          return '$p1, $district';
        }
        if (p1.isNotEmpty && p2.isNotEmpty && p1 != p2 && !isBanned(p1) && !isBanned(p2)) {
          return '$p1, $p2';
        }
        if (thana.isNotEmpty && !isBanned(thana)) return thana;
        if (p1.isNotEmpty && !isBanned(p1)) return p1;
        if (district.isNotEmpty && !isBanned(district)) return district;
      }
    } catch (_) {}

    return 'বর্তমান অবস্থান';
  }

  static const String _lastValidGpsWeatherKey = 'krishi_kotha_last_valid_gps_weather';

  /// শেষবার পাওয়া ভ্যালিড লাইভ ওয়েদার সেভ করা
  static Future<void> saveLastValidGpsWeather(WeatherInfoModel model) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastValidGpsWeatherKey, jsonEncode(model.toJson()));
    } catch (_) {}
  }

  /// শেষবার পাওয়া ভ্যালিড লাইভ ওয়েদার ক্যাশ থেকে দ্রুত (0ms) রিটার্ন করা
  static Future<WeatherInfoModel?> getLastValidGpsWeather() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_lastValidGpsWeatherKey);
      if (str != null && str.isNotEmpty) {
        final map = jsonDecode(str) as Map<String, dynamic>;
        return WeatherInfoModel.fromJson(map);
      }
    } catch (_) {}
    return null;
  }

  static String _openMeteoCodeToBangla(int code) {
    if (code == 0) return 'পরিষ্কার আকাশ';
    if (code == 1 || code == 2) return 'আংশিক মেঘলা';
    if (code == 3) return 'মেঘলা আকাশ';
    if (code == 45 || code == 48) return 'কুয়াশাচ্ছন্ন';
    if (code >= 51 && code <= 55) return 'ঝিরিঝিরি বৃষ্টি';
    if (code >= 61 && code <= 65) return 'বৃষ্টিপাত';
    if (code >= 80 && code <= 82) return 'ভারী বৃষ্টিপাত';
    if (code >= 95) return 'বজ্রঝড়';
    return 'পরিষ্কার আকাশ';
  }

  static String _openMeteoCodeToIcon(int code) {
    if (code == 0) return 'sunny';
    if (code == 1 || code == 2) return 'partly_cloudy';
    if (code == 3) return 'cloudy';
    if (code >= 51 && code <= 65) return 'rain';
    if (code >= 80 && code <= 82) return 'heavy_rain';
    if (code >= 95) return 'thunderstorm';
    return 'sunny';
  }

  /// কোঅর্ডিনেট ভিত্তিক আলট্রা-ফাস্ট প্যারালাল লাইভ আবহাওয়া ও ৫-দিনের পূর্বাভাস ফেচ করার মেথড
  static Future<WeatherInfoModel> getWeatherForCoordinates({
    required double lat,
    required double lon,
    String? locationName,
    bool forceRefresh = false,
  }) async {
    final apiKey = _apiKey;
    final queryParam = 'lat=$lat&lon=$lon';

    // ১. Parallel Fetch: রিভার্স জিওকোডিং (গ্রাম ও থানা), বর্তমান আবহাওয়া এবং ৫ দিনের পূর্বাভাস একই সাথে কল (Future.wait)
    final Future<String> geoFuture = (locationName != null &&
            locationName.trim().isNotEmpty &&
            locationName != 'বর্তমান অবস্থান' &&
            locationName != 'ওয়েদার লোড হচ্ছে...')
        ? Future.value(locationName.trim())
        : reverseGeocodeVillageThana(lat, lon);

    final currentWeatherUrl = Uri.parse(
      'https://api.openweathermap.org/data/2.5/weather?$queryParam&units=metric&appid=$apiKey',
    );
    final Future<http.Response> currentFuture =
        http.get(currentWeatherUrl).timeout(const Duration(seconds: 7));

    final forecastUrl = Uri.parse(
      'https://api.openweathermap.org/data/2.5/forecast?$queryParam&units=metric&appid=$apiKey',
    );
    final Future<http.Response> forecastFuture =
        http.get(forecastUrl).timeout(const Duration(seconds: 7));

    final results = await Future.wait([
      geoFuture.catchError((_) => 'বর্তমান অবস্থান'),
      currentFuture.catchError((_) => http.Response('', 500)),
      forecastFuture.catchError((_) => http.Response('', 500)),
    ]);

    String locLabel = results[0] as String;
    if (locLabel.isEmpty || locLabel == 'বর্তমান অবস্থান') {
      locLabel = 'বর্তমান অবস্থান';
    }

    final currentRes = results[1] as http.Response;
    final forecastRes = results[2] as http.Response;

    try {
      if (currentRes.statusCode == 200) {
        final currentData = jsonDecode(currentRes.body) as Map<String, dynamic>;
        final main = currentData['main'] as Map<String, dynamic>;
        final weatherList = currentData['weather'] as List<dynamic>? ?? [];
        final weatherObj = weatherList.isNotEmpty ? weatherList[0] as Map<String, dynamic> : <String, dynamic>{};
        final wind = currentData['wind'] as Map<String, dynamic>? ?? {};

        final double currentTemp = (main['temp'] as num).toDouble();
        final double feelsLike = (main['feels_like'] as num).toDouble();
        final int humidity = (main['humidity'] as num).toInt();
        final double windSpeed = ((wind['speed'] as num?)?.toDouble() ?? 2.5) * 3.6;
        final String weatherMain = weatherObj['main']?.toString() ?? 'Clear';
        final String weatherDesc = weatherObj['description']?.toString() ?? 'clear sky';
        final String conditionBn = _translateCondition(weatherMain, weatherDesc);

        List<DailyForecast> fiveDayForecast = [];
        int rainProbability = 20;

        if (forecastRes.statusCode == 200) {
          try {
            final forecastData = jsonDecode(forecastRes.body) as Map<String, dynamic>;
            final list = forecastData['list'] as List<dynamic>? ?? [];
            final nowLocal = DateTime.now();
            final String todayKey =
                '${nowLocal.year}-${nowLocal.month.toString().padLeft(2, '0')}-${nowLocal.day.toString().padLeft(2, '0')}';

            final Map<String, List<Map<String, dynamic>>> groupedByDay = {};
            final Map<String, DateTime> dateKeyToDateTime = {};

            for (final item in list) {
              final int dtSeconds = (item['dt'] as num?)?.toInt() ?? 0;
              final localDateTime = DateTime.fromMillisecondsSinceEpoch(
                dtSeconds * 1000,
                isUtc: true,
              ).toLocal();
              final dateKey =
                  '${localDateTime.year}-${localDateTime.month.toString().padLeft(2, '0')}-${localDateTime.day.toString().padLeft(2, '0')}';
              groupedByDay.putIfAbsent(dateKey, () => []).add(item as Map<String, dynamic>);
              dateKeyToDateTime.putIfAbsent(dateKey, () => localDateTime);
            }

            double todayMaxT = currentTemp;
            double todayMinT = currentTemp;
            double todayMaxPop = 0.0;
            String todayCondMain = weatherMain;
            String todayCondDesc = weatherDesc;

            if (groupedByDay.containsKey(todayKey) && groupedByDay[todayKey]!.isNotEmpty) {
              for (final it in groupedByDay[todayKey]!) {
                final m = it['main'] as Map<String, dynamic>;
                final tMax = (m['temp_max'] as num).toDouble();
                final tMin = (m['temp_min'] as num).toDouble();
                if (tMax > todayMaxT) todayMaxT = tMax;
                if (tMin < todayMinT) todayMinT = tMin;
                final pop = (it['pop'] as num?)?.toDouble() ?? 0.0;
                if (pop > todayMaxPop) todayMaxPop = pop;
              }
              final midItem = groupedByDay[todayKey]![groupedByDay[todayKey]!.length ~/ 2];
              final wList = midItem['weather'] as List<dynamic>? ?? [];
              if (wList.isNotEmpty) {
                todayCondMain = wList[0]['main']?.toString() ?? weatherMain;
                todayCondDesc = wList[0]['description']?.toString() ?? weatherDesc;
              }
            }

            rainProbability = (todayMaxPop * 100).round();
            fiveDayForecast.add(
              DailyForecast(
                dayNameBn: _getBanglaDayName(nowLocal),
                dateBn: '${BanglaNumberConverter.toBangla(nowLocal.day)} ${_getBanglaMonth(nowLocal.month)}',
                conditionBn: _translateCondition(todayCondMain, todayCondDesc),
                tempMax: todayMaxT,
                tempMin: todayMinT,
                rainProbability: (todayMaxPop * 100).round(),
                iconCode: _getIconCode(todayCondMain),
              ),
            );

            final futureDateKeys = groupedByDay.keys.where((k) => k.compareTo(todayKey) > 0).toList()..sort();
            for (final dateKey in futureDateKeys) {
              if (fiveDayForecast.length >= 5) break;
              final items = groupedByDay[dateKey]!;
              final targetDate = dateKeyToDateTime[dateKey] ?? nowLocal.add(Duration(days: fiveDayForecast.length));
              double maxT = -999.0;
              double minT = 999.0;
              double maxPop = 0.0;
              String condMain = 'Clear';
              String condDesc = 'clear';

              for (final it in items) {
                final m = it['main'] as Map<String, dynamic>;
                final tMax = (m['temp_max'] as num).toDouble();
                final tMin = (m['temp_min'] as num).toDouble();
                if (tMax > maxT) maxT = tMax;
                if (tMin < minT) minT = tMin;
                final pop = (it['pop'] as num?)?.toDouble() ?? 0.0;
                if (pop > maxPop) maxPop = pop;
              }
              if (items.isNotEmpty) {
                final midItem = items[items.length ~/ 2];
                final wList = midItem['weather'] as List<dynamic>? ?? [];
                if (wList.isNotEmpty) {
                  condMain = wList[0]['main']?.toString() ?? 'Clear';
                  condDesc = wList[0]['description']?.toString() ?? 'clear';
                }
              }
              fiveDayForecast.add(
                DailyForecast(
                  dayNameBn: _getBanglaDayName(targetDate, nowLocal),
                  dateBn: '${BanglaNumberConverter.toBangla(targetDate.day)} ${_getBanglaMonth(targetDate.month)}',
                  conditionBn: _translateCondition(condMain, condDesc),
                  tempMax: maxT == -999.0 ? currentTemp + 2.0 : maxT,
                  tempMin: minT == 999.0 ? currentTemp - 4.0 : minT,
                  rainProbability: (maxPop * 100).round(),
                  iconCode: _getIconCode(condMain),
                ),
              );
            }
          } catch (_) {}
        }

        if (fiveDayForecast.length < 5) {
          final baseNow = DateTime.now();
          while (fiveDayForecast.length < 5) {
            final idx = fiveDayForecast.length;
            final futureDate = baseNow.add(Duration(days: idx));
            fiveDayForecast.add(
              DailyForecast(
                dayNameBn: _getBanglaDayName(futureDate, baseNow),
                dateBn: '${BanglaNumberConverter.toBangla(futureDate.day)} ${_getBanglaMonth(futureDate.month)}',
                conditionBn: 'পরিষ্কার আকাশ',
                tempMax: currentTemp + (idx % 2 == 0 ? 1.0 : 2.0),
                tempMin: currentTemp - (idx % 2 == 0 ? 3.0 : 4.0),
                rainProbability: max(10, rainProbability - (idx * 3)),
                iconCode: 'sunny',
              ),
            );
          }
        }

        final weatherResult = WeatherInfoModel(
          district: locLabel,
          currentTemp: currentTemp,
          feelsLike: feelsLike,
          humidity: humidity,
          rainProbability: rainProbability,
          windSpeedKmH: windSpeed,
          conditionBn: conditionBn,
          farmingAdvice: 'লাইভ আবহাওয়া অনুযায়ী জমিতে নিয়মিত পরিচর্যা ও নিষ্কাশন ব্যবস্থা সচল রাখুন।',
          fiveDayForecast: fiveDayForecast,
          fetchedAt: DateTime.now(),
        );

        saveLastValidGpsWeather(weatherResult);
        return weatherResult;
      }
    } catch (e) {
      debugPrint('Weather coordinates API note: $e');
    }

    // ২. Open-Meteo ব্যাকআপ যদি OpenWeatherMap ব্যর্থ হয়
    try {
      final omUrl = Uri.parse(
        'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max&timezone=auto',
      );
      final omRes = await http.get(omUrl).timeout(const Duration(seconds: 6));
      if (omRes.statusCode == 200) {
        final omData = jsonDecode(omRes.body) as Map<String, dynamic>;
        final current = omData['current'] as Map<String, dynamic>? ?? {};
        final daily = omData['daily'] as Map<String, dynamic>? ?? {};
        final double currentTemp = (current['temperature_2m'] as num?)?.toDouble() ?? 28.0;
        final int humidity = (current['relative_humidity_2m'] as num?)?.toInt() ?? 70;
        final double windSpeed = (current['wind_speed_10m'] as num?)?.toDouble() ?? 10.0;
        final int wCode = (current['weather_code'] as num?)?.toInt() ?? 0;
        final String conditionBn = _openMeteoCodeToBangla(wCode);

        final dailyTimes = (daily['time'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [];
        final dailyMax = (daily['temperature_2m_max'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList() ?? [];
        final dailyMin = (daily['temperature_2m_min'] as List<dynamic>?)?.map((e) => (e as num).toDouble()).toList() ?? [];
        final dailyPop = (daily['precipitation_probability_max'] as List<dynamic>?)?.map((e) => (e as num).toInt()).toList() ?? [];
        final dailyCodes = (daily['weather_code'] as List<dynamic>?)?.map((e) => (e as num).toInt()).toList() ?? [];

        List<DailyForecast> fiveDayForecast = [];
        final baseNow = DateTime.now();

        for (int i = 0; i < min(5, dailyTimes.length); i++) {
          final dt = DateTime.tryParse(dailyTimes[i]) ?? baseNow.add(Duration(days: i));
          final maxT = i < dailyMax.length ? dailyMax[i] : currentTemp + 2.0;
          final minT = i < dailyMin.length ? dailyMin[i] : currentTemp - 3.0;
          final pop = i < dailyPop.length ? dailyPop[i] : 20;
          final code = i < dailyCodes.length ? dailyCodes[i] : 0;

          fiveDayForecast.add(
            DailyForecast(
              dayNameBn: _getBanglaDayName(dt, baseNow),
              dateBn: '${BanglaNumberConverter.toBangla(dt.day)} ${_getBanglaMonth(dt.month)}',
              conditionBn: _openMeteoCodeToBangla(code),
              tempMax: maxT,
              tempMin: minT,
              rainProbability: pop,
              iconCode: _openMeteoCodeToIcon(code),
            ),
          );
        }

        final weatherResult = WeatherInfoModel(
          district: locLabel,
          currentTemp: currentTemp,
          feelsLike: currentTemp,
          humidity: humidity,
          rainProbability: fiveDayForecast.isNotEmpty ? fiveDayForecast[0].rainProbability : 20,
          windSpeedKmH: windSpeed,
          conditionBn: conditionBn,
          farmingAdvice: 'লাইভ আবহাওয়া অনুযায়ী জমিতে নিয়মিত পরিচর্যা ও নিষ্কাশন ব্যবস্থা সচল রাখুন।',
          fiveDayForecast: fiveDayForecast,
          fetchedAt: DateTime.now(),
        );

        saveLastValidGpsWeather(weatherResult);
        return weatherResult;
      }
    } catch (_) {}

    // ৩. অফলাইন ক্যাশ চেক
    final cached = await getLastValidGpsWeather();
    if (cached != null) {
      return cached;
    }

    return _getFallbackWeather(locLabel);
  }

  /// জেলাভিত্তিক রিয়েল-টাইম আবহাওয়া ও ৫-দিনের পূর্বাভাস ফেচ করার মেথড (স্মার্ট ক্যাশিং সহ)
  static Future<WeatherInfoModel> getWeatherForDistrict(
    String district, {
    bool forceRefresh = false,
  }) async {
    final cleanDistrict = district.trim().replaceAll(' জেলা', '');
    final englishCity = _districtEnglishMap[cleanDistrict] ?? cleanDistrict;
    final apiKey = _apiKey;
    final cacheKey = 'weather_cache_${cleanDistrict.toLowerCase()}';

    // ১. স্মার্ট ক্যাশিং চেক: যদি forceRefresh না হয় এবং ক্যাশ ২ ঘণ্টার কম পুরনো হয়
    if (!forceRefresh) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cachedJsonStr = prefs.getString(cacheKey);
        if (cachedJsonStr != null && cachedJsonStr.isNotEmpty) {
          final cachedMap = jsonDecode(cachedJsonStr) as Map<String, dynamic>;
          final timestamp = cachedMap['timestamp'] as int? ?? 0;
          final cachedTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final diffMinutes = DateTime.now().difference(cachedTime).inMinutes;

          if (diffMinutes < 120) {
            // ২ ঘণ্টার কম সময় হলে সরাসরি লোকাল ক্যাশ থেকে ডেটা রিটার্ন
            lastApiCallTime = cachedTime;
            return WeatherInfoModel.fromJson(cachedMap['data'] as Map<String, dynamic>);
          }
        }
      } catch (cacheErr) {
        debugPrint('Weather cache read notice: $cacheErr');
      }
    }

    // ২. নতুন API কল করে ৫ দিনের পূর্বাভাস ও বর্তমান ডেটা আনয়ন (Lat/Lon নিখুঁত অ্যাকুরেসি সহ)
    try {
      final coords = _districtCoordsMap[cleanDistrict];
      final String queryParam = coords != null
          ? 'lat=${coords.lat}&lon=${coords.lon}'
          : 'q=$englishCity,BD';

      // রিয়েল-টাইম বর্তমান আবহাওয়া
      final currentWeatherUrl = Uri.parse(
        'https://api.openweathermap.org/data/2.5/weather?$queryParam&units=metric&appid=$apiKey',
      );
      final currentRes = await http.get(currentWeatherUrl).timeout(const Duration(seconds: 8));

      if (currentRes.statusCode == 200) {
        final currentData = jsonDecode(currentRes.body) as Map<String, dynamic>;
        final main = currentData['main'] as Map<String, dynamic>;
        final weatherList = currentData['weather'] as List<dynamic>? ?? [];
        final weatherObj = weatherList.isNotEmpty ? weatherList[0] as Map<String, dynamic> : <String, dynamic>{};
        final wind = currentData['wind'] as Map<String, dynamic>? ?? {};

        final double currentTemp = (main['temp'] as num).toDouble();
        final double feelsLike = (main['feels_like'] as num).toDouble();
        final int humidity = (main['humidity'] as num).toInt();
        final double windSpeed = ((wind['speed'] as num?)?.toDouble() ?? 2.5) * 3.6; // m/s to km/h
        final String weatherMain = weatherObj['main']?.toString() ?? 'Clear';
        final String weatherDesc = weatherObj['description']?.toString() ?? 'clear sky';
        final String conditionBn = _translateCondition(weatherMain, weatherDesc);

        // ৫-দিনের ৩ ঘণ্টা পরপর আসা ডেটা ফেচ (OpenWeather 5-day / 3-hour forecast)
        List<DailyForecast> fiveDayForecast = [];
        int rainProbability = 20;

        try {
          final forecastUrl = Uri.parse(
            'https://api.openweathermap.org/data/2.5/forecast?$queryParam&units=metric&appid=$apiKey',
          );
          final forecastRes = await http.get(forecastUrl).timeout(const Duration(seconds: 8));

          if (forecastRes.statusCode == 200) {
            final forecastData = jsonDecode(forecastRes.body) as Map<String, dynamic>;
            final list = forecastData['list'] as List<dynamic>? ?? [];

            final nowLocal = DateTime.now();
            final String todayKey =
                '${nowLocal.year}-${nowLocal.month.toString().padLeft(2, '0')}-${nowLocal.day.toString().padLeft(2, '0')}';

            // ১. নিখুঁত টাইমজোন কনভার্শন (.toLocal() দিয়ে ইউজারের লোকাল টাইমে রূপান্তর)
            final Map<String, List<Map<String, dynamic>>> groupedByDay = {};
            final Map<String, DateTime> dateKeyToDateTime = {};

            for (final item in list) {
              final int dtSeconds = (item['dt'] as num?)?.toInt() ?? 0;
              final localDateTime = DateTime.fromMillisecondsSinceEpoch(
                dtSeconds * 1000,
                isUtc: true,
              ).toLocal();

              final dateKey =
                  '${localDateTime.year}-${localDateTime.month.toString().padLeft(2, '0')}-${localDateTime.day.toString().padLeft(2, '0')}';
              groupedByDay.putIfAbsent(dateKey, () => []).add(item as Map<String, dynamic>);
              dateKeyToDateTime.putIfAbsent(dateKey, () => localDateTime);
            }

            // ২ ও ৩. "আজ" (Day 0) এর ডেটা প্রসেসিং (Current Weather API + ফোরকাস্টের আজকের ডেটা)
            double todayMaxT = currentTemp;
            double todayMinT = currentTemp;
            double todayMaxPop = 0.0;
            String todayCondMain = weatherMain;
            String todayCondDesc = weatherDesc;

            if (groupedByDay.containsKey(todayKey) && groupedByDay[todayKey]!.isNotEmpty) {
              final todayItems = groupedByDay[todayKey]!;
              for (final it in todayItems) {
                final m = it['main'] as Map<String, dynamic>;
                final tMax = (m['temp_max'] as num).toDouble();
                final tMin = (m['temp_min'] as num).toDouble();
                if (tMax > todayMaxT) todayMaxT = tMax;
                if (tMin < todayMinT) todayMinT = tMin;
                final pop = (it['pop'] as num?)?.toDouble() ?? 0.0;
                if (pop > todayMaxPop) todayMaxPop = pop;
              }
              final midItem = todayItems[todayItems.length ~/ 2];
              final wList = midItem['weather'] as List<dynamic>? ?? [];
              if (wList.isNotEmpty) {
                todayCondMain = wList[0]['main']?.toString() ?? weatherMain;
                todayCondDesc = wList[0]['description']?.toString() ?? weatherDesc;
              }
            } else {
              // লেট-নাইট এজ কেস: ফোরকাস্টে আজকের স্লট শেষ হয়ে গেলে Current Weather API (/weather) থেকে ডেটা নেওয়া
              final m = main;
              final tMax = (m['temp_max'] as num?)?.toDouble() ?? (currentTemp + 2.0);
              final tMin = (m['temp_min'] as num?)?.toDouble() ?? (currentTemp - 4.0);
              todayMaxT = max(tMax, currentTemp);
              todayMinT = min(tMin, currentTemp);
              if (list.isNotEmpty) {
                final firstPop = (list[0]['pop'] as num?)?.toDouble() ?? 0.0;
                todayMaxPop = firstPop;
              }
            }

            rainProbability = (todayMaxPop * 100).round();

            // "আজ" (Day 0) যোগ করা
            final String todayDateFormatted =
                '${BanglaNumberConverter.toBangla(nowLocal.day)} ${_getBanglaMonth(nowLocal.month)}';
            fiveDayForecast.add(
              DailyForecast(
                dayNameBn: _getBanglaDayName(nowLocal),
                dateBn: todayDateFormatted,
                conditionBn: _translateCondition(todayCondMain, todayCondDesc),
                tempMax: todayMaxT,
                tempMin: todayMinT,
                rainProbability: (todayMaxPop * 100).round(),
                iconCode: _getIconCode(todayCondMain),
              ),
            );

            // ভবিষ্যৎ দিনগুলো (Tomorrow, Day 2, Day 3, Day 4) সর্ট করে ক্রমান্বয়ে যোগ করা
            final futureDateKeys = groupedByDay.keys
                .where((k) => k.compareTo(todayKey) > 0)
                .toList()
              ..sort();

            for (final dateKey in futureDateKeys) {
              if (fiveDayForecast.length >= 5) break;

              final items = groupedByDay[dateKey]!;
              final targetDate = dateKeyToDateTime[dateKey] ?? nowLocal.add(Duration(days: fiveDayForecast.length));

              double maxT = -999.0;
              double minT = 999.0;
              double maxPop = 0.0;
              String condMain = 'Clear';
              String condDesc = 'clear';

              for (final it in items) {
                final m = it['main'] as Map<String, dynamic>;
                final tMax = (m['temp_max'] as num).toDouble();
                final tMin = (m['temp_min'] as num).toDouble();
                if (tMax > maxT) maxT = tMax;
                if (tMin < minT) minT = tMin;
                final pop = (it['pop'] as num?)?.toDouble() ?? 0.0;
                if (pop > maxPop) maxPop = pop;
              }

              if (items.isNotEmpty) {
                final midItem = items[items.length ~/ 2];
                final wList = midItem['weather'] as List<dynamic>? ?? [];
                if (wList.isNotEmpty) {
                  condMain = wList[0]['main']?.toString() ?? 'Clear';
                  condDesc = wList[0]['description']?.toString() ?? 'clear';
                }
              }

              final String dayName = _getBanglaDayName(targetDate, nowLocal);
              final String dateFormatted =
                  '${BanglaNumberConverter.toBangla(targetDate.day)} ${_getBanglaMonth(targetDate.month)}';

              fiveDayForecast.add(
                DailyForecast(
                  dayNameBn: dayName,
                  dateBn: dateFormatted,
                  conditionBn: _translateCondition(condMain, condDesc),
                  tempMax: maxT == -999.0 ? currentTemp + 2.0 : maxT,
                  tempMin: minT == 999.0 ? currentTemp - 4.0 : minT,
                  rainProbability: (maxPop * 100).round(),
                  iconCode: _getIconCode(condMain),
                ),
              );
            }
          }
        } catch (forecastErr) {
          debugPrint('Forecast fetch note: $forecastErr');
        }

        // যদি কোনো কারণে ৫ দিনের ডেটা অসম্পূর্ণ থাকে, প্রমিত প্রজেকশন দিয়ে ৫ দিন পূর্ণ করা
        if (fiveDayForecast.length < 5) {
          final baseNow = DateTime.now();
          while (fiveDayForecast.length < 5) {
            final idx = fiveDayForecast.length;
            final futureDate = baseNow.add(Duration(days: idx));
            final dayName = _getBanglaDayName(futureDate, baseNow);
            final String dateFormatted =
                '${BanglaNumberConverter.toBangla(futureDate.day)} ${_getBanglaMonth(futureDate.month)}';
            fiveDayForecast.add(
              DailyForecast(
                dayNameBn: dayName,
                dateBn: dateFormatted,
                conditionBn: 'পরিষ্কার আকাশ',
                tempMax: currentTemp + (idx % 2 == 0 ? 1.0 : 2.0),
                tempMin: currentTemp - (idx % 2 == 0 ? 3.0 : 4.0),
                rainProbability: max(10, rainProbability - (idx * 3)),
                iconCode: 'sunny',
              ),
            );
          }
        }

        // কৃষি পরামর্শ
        String advice;
        if (rainProbability >= 55 || conditionBn.contains('বৃষ্টি')) {
          advice = 'বৃষ্টির সম্ভাবনা থাকায় আজ জমিতে রাসায়নিক সার ও স্প্রে করা স্থগিত রাখুন। নিষ্কাশন নালা পরিষ্কার রাখুন।';
        } else if (currentTemp >= 33) {
          advice = 'উচ্চ তাপমাত্রা বিরাজ করছে। ফসলের জমিতে নিয়মিত সেচ নিশ্চিত করুন এবং মাটির রস ধরে রাখতে ব্যবস্থা নিন।';
        } else if (currentTemp <= 18) {
          advice = 'শীতল আবহাওয়া বিদ্যমান। বোরো বীজতলা ও শাকসবজির জমিতে কুয়াশাজনিত রোগ প্রতিরোধে যত্ন নিন।';
        } else {
          advice = 'মাটিতে অনুকূল আর্দ্রতা রয়েছে। বোরো ধান ও ফসলের জমিতে নিয়মমাফিক যত্ন ও সুষম সার প্রয়োগ করতে পারেন।';
        }

        final weatherResult = WeatherInfoModel(
          district: cleanDistrict,
          currentTemp: currentTemp,
          feelsLike: feelsLike,
          humidity: humidity,
          rainProbability: rainProbability,
          windSpeedKmH: windSpeed,
          conditionBn: conditionBn,
          farmingAdvice: advice,
          fiveDayForecast: fiveDayForecast,
          fetchedAt: DateTime.now(),
        );

        // ৩. লোকাল স্টোরেজে (SharedPreferences) ক্যাশ সেভ করা
        try {
          final prefs = await SharedPreferences.getInstance();
          final cachePayload = {
            'timestamp': DateTime.now().millisecondsSinceEpoch,
            'data': weatherResult.toJson(),
          };
          await prefs.setString(cacheKey, jsonEncode(cachePayload));
          lastApiCallTime = DateTime.now();
        } catch (saveErr) {
          debugPrint('Weather cache save note: $saveErr');
        }

        return weatherResult;
      }
    } catch (e) {
      debugPrint('Real-time Weather API notice for $district: $e');
    }

    // ৪. অফলাইন বা নেটওয়ার্ক এরর হলে ক্যাশ করা পুরনো ডেটা দেখানো
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJsonStr = prefs.getString(cacheKey);
      if (cachedJsonStr != null && cachedJsonStr.isNotEmpty) {
        final cachedMap = jsonDecode(cachedJsonStr) as Map<String, dynamic>;
        final cachedData = WeatherInfoModel.fromJson(cachedMap['data'] as Map<String, dynamic>);
        return cachedData;
      }
    } catch (_) {}

    // ক্যাশও না থাকলে নিরাপদ ফলব্যাক ডেটা
    return _getFallbackWeather(cleanDistrict);
  }

  /// ফলব্যাক অফলাইন আবহাওয়ার তথ্য (৫ দিন সহ)
  static WeatherInfoModel _getFallbackWeather(String district) {
    double temp = 28.5;
    int humidity = 72;
    int rainChance = 35;
    String condition = 'আংশিক মেঘলা';
    String advice = 'মাটিতে আর্দ্রতা ভালো আছে। বিকালে সবজি ও ধানের জমিতে হালকা সেচ দেওয়া যেতে পারে।';

    if (district == 'রংপুর' || district == 'দিনাজপুর' || district == 'বগুড়া') {
      temp = 27.0;
      humidity = 68;
      rainChance = 20;
      condition = 'রোদেলা ও শুষ্ক';
      advice = 'আবহাওয়া শুষ্ক রয়েছে। বোরো ধান ও আলুর জমিতে সেচ ও সার প্রয়োগের উপযুক্ত সময়।';
    } else if (district == 'সিলেট' || district == 'চট্টগ্রাম') {
      temp = 29.0;
      humidity = 84;
      rainChance = 65;
      condition = 'হালকা থেকে মাঝারি বৃষ্টি';
      advice = 'বৃষ্টির সম্ভাবনা থাকায় আজ জমিতে রাসায়নিক সার ও স্প্রে করা স্থগিত রাখুন। নালা পরিষ্কার রাখুন।';
    } else if (district == 'খুলনা' || district == 'যশোর' || district == 'বরিশাল') {
      temp = 30.5;
      humidity = 76;
      rainChance = 40;
      condition = 'উষ্ণ ও আর্দ্র';
      advice = 'গাছের গোড়ায় পানি জমতে দেবেন না। পোকার আক্রমণ পর্যবেক্ষণ করে ব্যবস্থা নিন।';
    }

    final now = DateTime.now();
    return WeatherInfoModel(
      district: district,
      currentTemp: temp,
      feelsLike: temp + 2.0,
      humidity: humidity,
      rainProbability: rainChance,
      windSpeedKmH: 14.5,
      conditionBn: condition,
      farmingAdvice: advice,
      fiveDayForecast: [
        DailyForecast(
          dayNameBn: _getBanglaDayName(now),
          dateBn: '${BanglaNumberConverter.toBangla(now.day)} ${_getBanglaMonth(now.month)}',
          conditionBn: 'আংশিক মেঘলা',
          tempMax: 31.0,
          tempMin: 22.0,
          rainProbability: 35,
          iconCode: 'partly_cloudy',
        ),
        DailyForecast(
          dayNameBn: _getBanglaDayName(now.add(const Duration(days: 1))),
          dateBn: '${BanglaNumberConverter.toBangla(now.add(const Duration(days: 1)).day)} ${_getBanglaMonth(now.add(const Duration(days: 1)).month)}',
          conditionBn: 'রোদেলা',
          tempMax: 32.5,
          tempMin: 23.0,
          rainProbability: 15,
          iconCode: 'sunny',
        ),
        DailyForecast(
          dayNameBn: _getBanglaDayName(now.add(const Duration(days: 2)), 2),
          dateBn: '${BanglaNumberConverter.toBangla(now.add(const Duration(days: 2)).day)} ${_getBanglaMonth(now.add(const Duration(days: 2)).month)}',
          conditionBn: 'বজ্রসহ বৃষ্টি',
          tempMax: 29.0,
          tempMin: 21.0,
          rainProbability: 75,
          iconCode: 'thunderstorm',
        ),
        DailyForecast(
          dayNameBn: _getBanglaDayName(now.add(const Duration(days: 3)), 3),
          dateBn: '${BanglaNumberConverter.toBangla(now.add(const Duration(days: 3)).day)} ${_getBanglaMonth(now.add(const Duration(days: 3)).month)}',
          conditionBn: 'রোদেলা',
          tempMax: 30.0,
          tempMin: 22.0,
          rainProbability: 20,
          iconCode: 'sunny',
        ),
        DailyForecast(
          dayNameBn: _getBanglaDayName(now.add(const Duration(days: 4)), 4),
          dateBn: '${BanglaNumberConverter.toBangla(now.add(const Duration(days: 4)).day)} ${_getBanglaMonth(now.add(const Duration(days: 4)).month)}',
          conditionBn: 'আংশিক মেঘলা',
          tempMax: 30.5,
          tempMin: 22.5,
          rainProbability: 25,
          iconCode: 'partly_cloudy',
        ),
      ],
      fetchedAt: now,
    );
  }
}
