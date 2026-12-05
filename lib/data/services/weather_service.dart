import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/config/api_config.dart';
import '../../core/utils/bangla_number_converter.dart';
import '../models/weather_info_model.dart';

class WeatherService {
  /// সর্বশেষ সফল API কলের টাইমস্ট্যাম্প (থ্রটলিং চেকিংয়ের জন্য)
  static DateTime? lastApiCallTime;
  static int _lastNominatimCallMs = 0;
  static const String _nominatimCacheKey = 'krishi_kotha_nominatim_cache_v3';
  static const String weatherLastUpdatedAtKey = 'weather_last_updated_at';
  static const String locationLastUpdatedAtKey = 'location_last_updated_at';
  static const Duration weatherCacheDuration = Duration(minutes: 60);
  static const Duration locationCacheDuration = Duration(minutes: 10);

  static Future<DateTime?> getWeatherLastUpdatedAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(weatherLastUpdatedAtKey);
      if (ms != null && ms > 0) {
        return DateTime.fromMillisecondsSinceEpoch(ms);
      }
    } catch (_) {}
    return null;
  }

  static Future<DateTime?> getLocationLastUpdatedAt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(locationLastUpdatedAtKey);
      if (ms != null && ms > 0) {
        return DateTime.fromMillisecondsSinceEpoch(ms);
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> isWeatherCacheFresh() async {
    final ts = await getWeatherLastUpdatedAt();
    if (ts == null) return false;
    return DateTime.now().difference(ts) < weatherCacheDuration;
  }

  static Future<bool> isLocationCacheFresh() async {
    final ts = await getLocationLastUpdatedAt();
    if (ts == null) return false;
    return DateTime.now().difference(ts) < locationCacheDuration;
  }

  static Future<void> markWeatherUpdated([DateTime? at]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ts = at ?? DateTime.now();
      await prefs.setInt(weatherLastUpdatedAtKey, ts.millisecondsSinceEpoch);
      lastApiCallTime = ts;
    } catch (_) {}
  }

  static Future<void> markLocationUpdated([DateTime? at]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ts = at ?? DateTime.now();
      await prefs.setInt(locationLastUpdatedAtKey, ts.millisecondsSinceEpoch);
    } catch (_) {}
  }

  /// Secure Backend Proxy URL (WEATHER_API_KEY কখনোই ক্লায়েন্ট অ্যাপে রাখা হয় না)
  static String get _weatherProxyBaseUrl {
    try {
      final url = dotenv.env['WEATHER_PROXY_URL'];
      if (url != null && url.trim().isNotEmpty) {
        return url.trim();
      }
    } catch (_) {}
    return 'https://us-central1-krishikotha-app.cloudfunctions.net/getWeatherForecast';
  }

  /// দুটি GPS স্থানাঙ্কের মধ্যে দূরত্ব (কিলোমিটার)
  static double _distanceKm(double lat1, double lon1, double lat2, double lon2) {
    const double r = 6371.0;
    final double dLat = (lat2 - lat1) * pi / 180.0;
    final double dLon = (lon2 - lon1) * pi / 180.0;
    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * pi / 180.0) * cos(lat2 * pi / 180.0) * sin(dLon / 2) * sin(dLon / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  /// অবস্থান >= 500m (0.5 km) পরিবর্তন হয়েছে কিনা যাচাই
  static bool hasSignificantLocationChange(double lat, double lon, double? cachedLat, double? cachedLon) {
    if (cachedLat == null || cachedLon == null) return true;
    return _distanceKm(lat, lon, cachedLat, cachedLon) >= 0.5;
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

  /// রিয়েল GPS Lat/Lon থেকে ডায়নামিকভাবে থানা/উপজেলা ও জেলা নির্ধারণ করার মেথড (১০ মিনিট স্মার্ট ক্যাশ সহ)
  static Future<String> reverseGeocodeVillageThana(
    double lat,
    double lon, {
    bool forceRefresh = false,
  }) async {
    const bannedWords = [
      'বিভাগ',
      'Division',
    ];

    String cleanName(String? n) {
      if (n == null) return '';
      return n
          .replaceAll(RegExp(r'\b(District|Upazila|Thana|Division)\b', caseSensitive: false), '')
          .replaceAll('উপজেলা', '')
          .replaceAll('জেলা', '')
          .replaceAll('বিভাগ', '')
          .replaceAll('গ্রাম', '')
          .replaceAll('শহর', '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }

    bool isBanned(String n) {
      if (n.isEmpty) return true;
      return bannedWords.any((w) => n.toLowerCase().contains(w.toLowerCase()));
    }

    // ০. ১০ মিনিটের স্মার্ট লোকেশন ক্যাশ চেক (location_last_updated_at)
    if (!forceRefresh) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final rawNom = prefs.getString(_nominatimCacheKey);
        if (rawNom != null && rawNom.isNotEmpty) {
          final nomMap = jsonDecode(rawNom) as Map<String, dynamic>;
          final cLat = (nomMap['lat'] as num?)?.toDouble();
          final cLon = (nomMap['lon'] as num?)?.toDouble();
          final cPlace = nomMap['placeName']?.toString() ?? '';
          final locationFresh = await isLocationCacheFresh();
          if (cPlace.isNotEmpty &&
              cPlace != 'লোকেশন লোড হচ্ছে...' &&
              cPlace.contains(',') &&
              (locationFresh || !hasSignificantLocationChange(lat, lon, cLat, cLon))) {
            return cPlace;
          }
        }
      } catch (_) {}
    }

    // ১. Nominatim OpenStreetMap (format=jsonv2, 1 Request/second সীমা)
    try {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final waitMs = max(0, 1000 - (nowMs - _lastNominatimCallMs));
      if (waitMs > 0) {
        await Future.delayed(Duration(milliseconds: waitMs));
      }
      _lastNominatimCallMs = DateTime.now().millisecondsSinceEpoch;

      final url = ApiConfig.nominatimReverseUri(lat, lon);
      final res = await http
          .get(url, headers: ApiConfig.nominatimHeaders)
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final a = data['address'] as Map<String, dynamic>? ?? {};

        String district = cleanName((a['state_district'] ??
                a['district'] ??
                a['city'] ??
                '')
            .toString());
        if (isBanned(district)) district = '';

        final areaCandidates = [
          a['upazila'],
          a['subdistrict'],
          a['county'],
          a['municipality'],
          a['city_district'],
          a['town'],
          a['suburb'],
          a['village'],
          a['hamlet'],
          a['neighbourhood'],
          a['thana'],
          a['locality'],
        ];

        String thanaOrArea = '';
        for (final raw in areaCandidates) {
          final cleaned = cleanName(raw?.toString());
          if (cleaned.isNotEmpty && !isBanned(cleaned) && cleaned != district) {
            thanaOrArea = cleaned;
            break;
          }
        }

        // address অবজেক্টে আলাদা থানা/উপজেলা না পাওয়া গেলে display_name থেকে জেলার ঠিক আগের অংশ নেওয়া
        if (thanaOrArea.isEmpty) {
          final displayName = (data['display_name'] ?? '').toString();
          if (displayName.isNotEmpty) {
            final parts = displayName
                .split(',')
                .map((p) => cleanName(p))
                .where((p) =>
                    p.isNotEmpty &&
                    !isBanned(p) &&
                    p != 'বাংলাদেশ' &&
                    p.toLowerCase() != 'bangladesh' &&
                    !RegExp(r'^\d+$').hasMatch(p))
                .toList();
            if (district.isNotEmpty) {
              final distIdx = parts.indexWhere(
                  (p) => p == district || p.contains(district) || district.contains(p));
              if (distIdx > 0) {
                thanaOrArea = parts[distIdx - 1];
              }
            }
            if (thanaOrArea.isEmpty && parts.length >= 2) {
              for (final p in parts) {
                if (p != district) {
                  thanaOrArea = p;
                  break;
                }
              }
            }
          }
        }

        String resolved = '';
        if (thanaOrArea.isNotEmpty && district.isNotEmpty && thanaOrArea != district) {
          resolved = '$thanaOrArea, $district';
        } else if (thanaOrArea.isNotEmpty) {
          resolved = thanaOrArea;
        } else if (district.isNotEmpty) {
          resolved = district;
        }

        if (resolved.isNotEmpty) {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(
              _nominatimCacheKey,
              jsonEncode({
                'lat': lat,
                'lon': lon,
                'placeName': resolved,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              }),
            );
            await markLocationUpdated();
          } catch (_) {}
          return resolved;
        }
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

        String resolvedFallback = '';
        if (thana.isNotEmpty && district.isNotEmpty && thana != district && !isBanned(thana) && !isBanned(district)) {
          resolvedFallback = '$thana, $district';
        } else if (p1.isNotEmpty && thana.isNotEmpty && p1 != thana && !isBanned(p1) && !isBanned(thana)) {
          resolvedFallback = '$p1, $thana';
        } else if (p1.isNotEmpty && district.isNotEmpty && p1 != district && !isBanned(p1) && !isBanned(district)) {
          resolvedFallback = '$p1, $district';
        } else if (p1.isNotEmpty && p2.isNotEmpty && p1 != p2 && !isBanned(p1) && !isBanned(p2)) {
          resolvedFallback = '$p1, $p2';
        } else if (thana.isNotEmpty && !isBanned(thana)) {
          resolvedFallback = thana;
        } else if (p1.isNotEmpty && !isBanned(p1)) {
          resolvedFallback = p1;
        } else if (district.isNotEmpty && !isBanned(district)) {
          resolvedFallback = district;
        }
        if (resolvedFallback.isNotEmpty) {
          await markLocationUpdated();
          return resolvedFallback;
        }
      }
    } catch (_) {}

    return 'লোকেশন লোড হচ্ছে...';
  }

  static const String _lastValidGpsWeatherKey = 'krishi_kotha_last_valid_gps_weather_v3';

  /// শেষবার পাওয়া ভ্যালিড লাইভ ওয়েদার সেভ করা (১ ঘণ্টার ওয়েদার ক্যাশ টাইমস্ট্যাম্পসহ)
  static Future<void> saveLastValidGpsWeather(
    WeatherInfoModel model, {
    bool updateWeatherTimestamp = true,
  }) async {
    if (model.district.trim().isEmpty ||
        model.district == 'লোকেশন লোড হচ্ছে...' ||
        model.district == 'বর্তমান অবস্থান') {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastValidGpsWeatherKey, jsonEncode(model.toJson()));
      if (updateWeatherTimestamp) {
        await markWeatherUpdated(model.fetchedAt ?? DateTime.now());
      }
    } catch (_) {}
  }

  /// শেষবার পাওয়া ভ্যালিড লাইভ ওয়েদার ক্যাশ থেকে দ্রুত (0ms) রিটার্ন করা
  static Future<WeatherInfoModel?> getLastValidGpsWeather() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_lastValidGpsWeatherKey);
      if (str != null && str.isNotEmpty) {
        final map = jsonDecode(str) as Map<String, dynamic>;
        final model = WeatherInfoModel.fromJson(map);
        if (model.district.trim().isEmpty ||
            model.district == 'লোকেশন লোড হচ্ছে...' ||
            model.district == 'বর্তমান অবস্থান') {
          return null;
        }
        return model;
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

  static String _weatherApiTextToIcon(String text) {
    final t = text.toLowerCase();
    if (t.contains('বজ্র') || t.contains('thunder')) return 'thunderstorm';
    if (t.contains('ভারী বৃষ্টি') || t.contains('heavy rain')) return 'heavy_rain';
    if (t.contains('বৃষ্টি') || t.contains('rain') || t.contains('drizzle')) return 'rain';
    if (t.contains('আংশিক মেঘ') || t.contains('partly')) return 'partly_cloudy';
    if (t.contains('মেঘ') || t.contains('cloud') || t.contains('overcast')) return 'cloudy';
    return 'sunny';
  }

  /// কোঅর্ডিনেট ভিত্তিক আলট্রা-ফাস্ট প্যারালাল লাইভ আবহাওয়া (১ ঘণ্টা ওয়েদার + ১০ মিনিট লোকেশন স্মার্ট ক্যাশ)
  static Future<WeatherInfoModel> getWeatherForCoordinates({
    required double lat,
    required double lon,
    double? accuracyMeters,
    String? locationName,
    bool forceRefresh = false,
  }) async {
    // ০. কেন্দ্রীয় ১ ঘণ্টা (ওয়েদার) ও ১০ মিনিট (লোকেশন) ক্যাশ যাচাই
    if (!forceRefresh) {
      final weatherFresh = await isWeatherCacheFresh();
      final cachedWeather = await getLastValidGpsWeather();
      if (weatherFresh && cachedWeather != null) {
        final locationFresh = await isLocationCacheFresh();
        if (locationFresh) {
          return cachedWeather;
        }
        // ১০ মিনিট পার হয়েছে কিন্তু ১ ঘণ্টা হয়নি: শুধু লোকেশন আপডেট, WeatherAPI কল নয়
        final freshLoc = (locationName != null &&
                locationName.trim().isNotEmpty &&
                locationName != 'বর্তমান অবস্থান' &&
                locationName != 'লোকেশন লোড হচ্ছে...' &&
                locationName != 'ওয়েদার লোড হচ্ছে...')
            ? locationName.trim()
            : await reverseGeocodeVillageThana(lat, lon, forceRefresh: true);
        if (freshLoc.isNotEmpty && freshLoc != 'লোকেশন লোড হচ্ছে...') {
          final updatedModel = WeatherInfoModel(
            district: freshLoc,
            currentTemp: cachedWeather.currentTemp,
            feelsLike: cachedWeather.feelsLike,
            humidity: cachedWeather.humidity,
            rainProbability: cachedWeather.rainProbability,
            windSpeedKmH: cachedWeather.windSpeedKmH,
            conditionBn: cachedWeather.conditionBn,
            farmingAdvice: cachedWeather.farmingAdvice,
            fiveDayForecast: cachedWeather.fiveDayForecast,
            fetchedAt: cachedWeather.fetchedAt,
            lat: lat,
            lon: lon,
            accuracyMeters: accuracyMeters ?? cachedWeather.accuracyMeters,
            uv: cachedWeather.uv,
            windDir: cachedWeather.windDir,
            sunrise: cachedWeather.sunrise,
            sunset: cachedWeather.sunset,
          );
          await saveLastValidGpsWeather(updatedModel, updateWeatherTimestamp: false);
          return updatedModel;
        }
        return cachedWeather;
      }
    }

    // ১. Parallel Fetch: Nominatim Reverse Geocoding (থানা/উপজেলা, জেলা) এবং WeatherAPI Proxy একসাথে
    final Future<String> geoFuture = (locationName != null &&
            locationName.trim().isNotEmpty &&
            locationName != 'বর্তমান অবস্থান' &&
            locationName != 'লোকেশন লোড হচ্ছে...' &&
            locationName != 'ওয়েদার লোড হচ্ছে...')
        ? Future.value(locationName.trim())
        : reverseGeocodeVillageThana(lat, lon, forceRefresh: forceRefresh);

    final weatherUrl = ApiConfig.weatherForecastUri(lat, lon);
    final Future<http.Response> proxyFuture =
        http.get(weatherUrl).timeout(const Duration(seconds: 8));

    final results = await Future.wait([
      geoFuture.catchError((_) => 'লোকেশন লোড হচ্ছে...'),
      proxyFuture.catchError((_) => http.Response('', 500)),
    ]);

    String locLabel = results[0] as String;
    if (locLabel.isEmpty || locLabel == 'বর্তমান অবস্থান' || locLabel == 'লোকেশন লোড হচ্ছে...') {
      // ভ্যালিডেশন গার্ড: আগের ভ্যালিড রিয়েল লোকেশন মুছে ফেলবে না
      final prevCached = await getLastValidGpsWeather();
      if (prevCached != null &&
          prevCached.district.isNotEmpty &&
          prevCached.district != 'বর্তমান অবস্থান' &&
          prevCached.district != 'লোকেশন লোড হচ্ছে...' &&
          !hasSignificantLocationChange(lat, lon, prevCached.lat, prevCached.lon)) {
        locLabel = prevCached.district;
      } else {
        locLabel = 'লোকেশন লোড হচ্ছে...';
      }
    }

    final proxyRes = results[1] as http.Response;

    try {
      if (proxyRes.statusCode == 200) {
        final wData = jsonDecode(proxyRes.body) as Map<String, dynamic>;
        final cur = wData['current'] as Map<String, dynamic>?;
        if (cur != null) {
          final double currentTemp = (cur['temp_c'] as num?)?.toDouble() ?? 28.0;
          final double feelsLike = (cur['feelslike_c'] as num?)?.toDouble() ?? currentTemp;
          final int humidity = (cur['humidity'] as num?)?.toInt() ?? 70;
          final double windSpeed = (cur['wind_kph'] as num?)?.toDouble() ?? 10.0;
          final String windDir = cur['wind_dir']?.toString() ?? '';
          final double uv = (cur['uv'] as num?)?.toDouble() ?? 0.0;
          final condMap = cur['condition'] as Map<String, dynamic>? ?? {};
          final String conditionBn = (condMap['text']?.toString() ?? 'পরিষ্কার আকাশ').trim();

          final forecastObj = wData['forecast'] as Map<String, dynamic>? ?? {};
          final fDays = forecastObj['forecastday'] as List<dynamic>? ?? [];
          final baseNow = DateTime.now();

          List<DailyForecast> fiveDayForecast = [];
          int rainProbability = 20;
          String todaySunrise = '6:08 AM';
          String todaySunset = '5:15 PM';

          for (int i = 0; i < min(5, fDays.length); i++) {
            final fd = fDays[i] as Map<String, dynamic>;
            final dayMap = fd['day'] as Map<String, dynamic>? ?? {};
            final astroMap = fd['astro'] as Map<String, dynamic>? ?? {};
            final dCond = dayMap['condition'] as Map<String, dynamic>? ?? {};

            final dt = fd['date'] != null
                ? (DateTime.tryParse(fd['date'].toString()) ?? baseNow.add(Duration(days: i)))
                : baseNow.add(Duration(days: i));
            final double maxT = (dayMap['maxtemp_c'] as num?)?.toDouble() ?? (currentTemp + 2.0);
            final double minT = (dayMap['mintemp_c'] as num?)?.toDouble() ?? (currentTemp - 3.0);
            final int pop = (dayMap['daily_chance_of_rain'] as num?)?.toInt() ?? 20;
            final String dayCondBn = (dCond['text']?.toString() ?? conditionBn).trim();
            final String rawIconUrl = dCond['icon']?.toString() ?? '';
            final String iconUrl = rawIconUrl.startsWith('//') ? 'https:$rawIconUrl' : rawIconUrl;
            final String sunrise = astroMap['sunrise']?.toString() ?? '6:08 AM';
            final String sunset = astroMap['sunset']?.toString() ?? '5:15 PM';

            if (i == 0) {
              rainProbability = pop;
              todaySunrise = sunrise;
              todaySunset = sunset;
            }

            fiveDayForecast.add(
              DailyForecast(
                dayNameBn: _getBanglaDayName(dt, baseNow),
                dateBn: '${BanglaNumberConverter.toBangla(dt.day)} ${_getBanglaMonth(dt.month)}',
                conditionBn: dayCondBn,
                tempMax: maxT,
                tempMin: minT,
                rainProbability: pop,
                iconCode: _weatherApiTextToIcon(dayCondBn),
                sunrise: sunrise,
                sunset: sunset,
                iconUrl: iconUrl,
              ),
            );
          }

          if (fiveDayForecast.length < 5) {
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
                  sunrise: todaySunrise,
                  sunset: todaySunset,
                ),
              );
            }
          }

          final alertsList =
              (wData['alerts']?['alert'] as List<dynamic>?) ?? [];
          String advice =
              'লাইভ আবহাওয়া অনুযায়ী জমিতে নিয়মিত পরিচর্যা ও নিষ্কাশন ব্যবস্থা সচল রাখুন।';
          if (alertsList.isNotEmpty) {
            final firstAlert = alertsList.first as Map<String, dynamic>? ?? {};
            final alertTitle =
                (firstAlert['headline'] ?? firstAlert['event'] ?? '')
                    .toString()
                    .trim();
            if (alertTitle.isNotEmpty) {
              advice = 'সতর্কতা: $alertTitle — $advice';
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
            farmingAdvice: advice,
            fiveDayForecast: fiveDayForecast,
            fetchedAt: DateTime.now(),
            lat: lat,
            lon: lon,
            accuracyMeters: accuracyMeters,
            uv: uv,
            windDir: windDir,
            sunrise: todaySunrise,
            sunset: todaySunset,
          );

          saveLastValidGpsWeather(weatherResult);
          return weatherResult;
        }
      }
    } catch (e) {
      debugPrint('Weather proxy API note: $e');
    }

    // ২. Open-Meteo ব্যাকআপ যদি প্রক্সি সাময়িক অনুপলব্ধ থাকে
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
          lat: lat,
          lon: lon,
          accuracyMeters: accuracyMeters,
        );

        saveLastValidGpsWeather(weatherResult);
        return weatherResult;
      }
    } catch (_) {}

    // ৩. অফলাইন ক্যাশ চেক (কোনো অনুমানভিত্তিক/ভুয়া ডেটা নয়)
    final cached = await getLastValidGpsWeather();
    if (cached != null) {
      return cached;
    }

    throw Exception('আবহাওয়ার তথ্য পাওয়া যায়নি');
  }

  /// জেলাভিত্তিক রিয়েল-টাইম আবহাওয়া ও ৫-দিনের পূর্বাভাস ফেচ করার মেথড (স্মার্ট ক্যাশিং ও সিকিউর প্রক্সি সহ)
  static Future<WeatherInfoModel> getWeatherForDistrict(
    String district, {
    bool forceRefresh = false,
  }) async {
    final cleanDistrict = district.trim().replaceAll(' জেলা', '');
    final coords = _districtCoordsMap[cleanDistrict];
    if (coords == null) {
      throw Exception('অবৈধ বা অজানা জেলা: $cleanDistrict');
    }
    return getWeatherForCoordinates(
      lat: coords.lat,
      lon: coords.lon,
      locationName: cleanDistrict,
      forceRefresh: forceRefresh,
    );
  }
}
