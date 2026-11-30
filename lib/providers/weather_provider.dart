import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/utils/bangla_number_converter.dart';
import '../core/widgets/app_warning_dialog.dart';
import '../data/models/weather_info_model.dart';
import '../data/services/weather_service.dart';

class WeatherProvider extends ChangeNotifier {
  WeatherInfoModel? _weatherInfo;
  bool _isLoading = false;
  String? _errorMessage;
  String _selectedDistrict = 'ওয়েদার লোড হচ্ছে...';
  DateTime? _lastApiCallTime;

  bool _isLocationDisabled = false;

  bool get isLocationDisabled => _isLocationDisabled;
  WeatherInfoModel? get weatherInfo => _weatherInfo;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String get selectedDistrict => _selectedDistrict;
  String get currentDistrict => _selectedDistrict;
  DateTime? get lastApiCallTime => _lastApiCallTime ?? WeatherService.lastApiCallTime ?? _weatherInfo?.fetchedAt;

  WeatherProvider() {
    _initWeatherWithCacheAndLiveGps();
  }

  /// ০ মিলিসেকেন্ডে ইনস্ট্যান্ট ক্যাশ লোড এবং ব্যাকগ্রাউন্ডে প্যারালাল লাইভ ফেচ
  Future<void> _initWeatherWithCacheAndLiveGps() async {
    try {
      final cached = await WeatherService.getLastValidGpsWeather();
      if (cached != null) {
        _weatherInfo = cached;
        _selectedDistrict = cached.district;
        _isLocationDisabled = false;
        notifyListeners();
      } else {
        _selectedDistrict = 'ওয়েদার লোড হচ্ছে...';
      }
    } catch (_) {}

    await determinePositionAndFetchWeather();
  }

  void setLocationDisabled(bool disabled) {
    _isLocationDisabled = disabled;
    notifyListeners();
  }

  Future<void> determinePositionAndFetchWeather() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _isLocationDisabled = true;
      _isLoading = false;
      notifyListeners();
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _isLocationDisabled = true;
        _isLoading = false;
        notifyListeners();
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _isLocationDisabled = true;
      _isLoading = false;
      notifyListeners();
      return;
    }

    // লোকেশন সার্ভিস ও পারমিশন অন আছে — কোনো অবস্থাতেই লোকেশন বন্ধ দেখাবে না
    _isLocationDisabled = false;
    if (_weatherInfo == null) {
      _isLoading = true;
      notifyListeners();
    }

    Position? position;
    try {
      // ১ম ধাপ: High Accuracy (১০ সেকেন্ড)
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (_) {
      try {
        // ২য় ধাপ: টাইমআউট হলে Medium Accuracy (১৫ সেকেন্ড)
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 15),
          ),
        );
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }
    }

    if (position != null) {
      await fetchWeatherByCoords(position.latitude, position.longitude);
    } else {
      // জিপিএস ফিক্স হতে বিলম্ব বা সিগন্যাল ওয়ার্ম-আপের জন্য কখনোই লোকেশন বন্ধ দেখাবে না
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchWeatherByCoords(double lat, double lon, [String? locationName]) async {
    _isLocationDisabled = false;
    if (_weatherInfo == null) {
      _selectedDistrict = (locationName != null && locationName.isNotEmpty) ? locationName : 'ওয়েদার লোড হচ্ছে...';
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }

    try {
      final info = await WeatherService.getWeatherForCoordinates(
        lat: lat,
        lon: lon,
        locationName: locationName,
        forceRefresh: true,
      );
      _weatherInfo = info;
      _selectedDistrict = info.district;
      _lastApiCallTime = DateTime.now();
      _isLoading = false;
      _errorMessage = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'আবহাওয়ার তথ্য লোড করা যায়নি';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// অ্যাপে ফিরে এলে স্ক্রিন ক্লিয়ার বা '০০০' না করে ব্যাকগ্রাউন্ডে ফ্রেশ ওয়েদার লোড
  Future<void> refreshWeatherInBackground() async {
    if (_isLocationDisabled) return;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return;

      Position? position;
      try {
        position = await Geolocator.getLastKnownPosition();
        position ??= await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 6),
          ),
        );
      } catch (_) {}

      if (position == null) return;

      final lat = position.latitude;
      final lon = position.longitude;
      final locName = await WeatherService.reverseGeocodeVillageThana(lat, lon);

      final info = await WeatherService.getWeatherForCoordinates(
        lat: lat,
        lon: lon,
        locationName: locName,
        forceRefresh: true,
      );
      _weatherInfo = info;
      _selectedDistrict = locName;
      _lastApiCallTime = DateTime.now();
      _isLocationDisabled = false;
      notifyListeners();
    } catch (_) {}
  }

  /// ডেটা ফেচিং মেথড (স্মার্ট ক্যাশিং সাপোর্ট সহ)
  Future<void> fetchWeather(String district, {bool forceRefresh = false}) async {
    final clean = district.trim().replaceAll(' জেলা', '');
    if (clean.isEmpty) return;
    _selectedDistrict = clean;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _weatherInfo = await WeatherService.getWeatherForDistrict(
        clean,
        forceRefresh: forceRefresh,
      );
      _lastApiCallTime = WeatherService.lastApiCallTime ?? _weatherInfo?.fetchedAt ?? DateTime.now();
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'আবহাওয়ার তথ্য লোড করা যায়নি';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// ম্যানুয়াল রিফ্রেশ মেথড (কাস্টম লোগো ডায়ালগ ও ১০ মিনিট থ্রটলিং প্রটেকশন সহ)
  Future<void> manualRefresh(BuildContext context) async {
    final now = DateTime.now();
    DateTime? lastCall = _lastApiCallTime ?? WeatherService.lastApiCallTime ?? _weatherInfo?.fetchedAt;

    if (lastCall == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cachedJsonStr = prefs.getString('weather_cache_${_selectedDistrict.toLowerCase()}');
        if (cachedJsonStr != null && cachedJsonStr.isNotEmpty) {
          final cachedMap = jsonDecode(cachedJsonStr) as Map<String, dynamic>;
          final timestamp = cachedMap['timestamp'] as int? ?? 0;
          if (timestamp > 0) {
            lastCall = DateTime.fromMillisecondsSinceEpoch(timestamp);
          }
        }
      } catch (_) {}
    }

    if (lastCall != null) {
      final diffMinutes = now.difference(lastCall).inMinutes;

      // কন্ডিশন ১: যদি শেষ আপডেটের সময় ১০ মিনিটের কম হয়
      if (diffMinutes < 10) {
        if (context.mounted) {
          final String minutesBn = diffMinutes <= 0
              ? '১'
              : BanglaNumberConverter.toBangla(diffMinutes);
          showAppLogoDialog(
            context,
            title: 'আবহাওয়ার তথ্য আপডেট',
            message: 'আবহাওয়ার তথ্য ইতিমধ্যেই আপডেট করা আছে। $minutesBn মিনিট আগে সর্বশেষ আপডেট হয়েছে।',
            primaryColor: const Color(0xFF2E7D32),
            buttonText: 'বুঝেছি',
          );
        }
        return;
      }
    }

    // কন্ডিশন ২: ১০ মিনিট পার হলে নতুনভাবে API কল করে ডেটা আপডেট করা
    _isLoading = true;
    notifyListeners();

    try {
      final isServiceEnabled = await Geolocator.isLocationServiceEnabled();
      if (isServiceEnabled) {
        await determinePositionAndFetchWeather();
      } else {
        final updatedInfo = await WeatherService.getWeatherForDistrict(
          _selectedDistrict,
          forceRefresh: true,
        );
        _weatherInfo = updatedInfo;
        _lastApiCallTime = DateTime.now();
        _isLoading = false;
        notifyListeners();
      }

      if (context.mounted && !_isLocationDisabled) {
        showAppLogoDialog(
          context,
          title: 'সফল হয়েছে!',
          message: 'আবহাওয়ার তথ্য সফলভাবে আপডেট হয়েছে।',
          primaryColor: const Color(0xFF2E7D32),
          buttonText: 'ঠিক আছে',
        );
      }
    } catch (e) {
      _isLoading = false;
      notifyListeners();

      if (context.mounted) {
        showAppLogoDialog(
          context,
          title: 'ব্যর্থ হয়েছে',
          message: 'ইন্টারনেট সংযোগ নেই বা আবহাওয়ার তথ্য আপডেট করা যায়নি। অনুগ্রহ করে সংযোগ পরীক্ষা করুন।',
          primaryColor: const Color(0xFFD32F2F),
          buttonText: 'ঠিক আছে',
        );
      }
    }
  }

  void updateDistrict(String district, {bool forceRefresh = false}) {
    final clean = district.trim().replaceAll(' জেলা', '');
    if (clean.isNotEmpty && (_selectedDistrict != clean || forceRefresh)) {
      fetchWeather(clean, forceRefresh: forceRefresh);
    }
  }

  void changeDistrict(String district, {bool forceRefresh = false}) =>
      updateDistrict(district, forceRefresh: forceRefresh);

  void setInitialDistrict(String district, {bool forceRefresh = false}) {
    final clean = district.trim().replaceAll(' জেলা', '');
    if (clean.isNotEmpty && (_selectedDistrict != clean || forceRefresh)) {
      fetchWeather(clean, forceRefresh: forceRefresh);
    }
  }

  /// ফায়ারস্টোর বা প্রোফাইল জেলা পরিবর্তন হলে ক্যাশ (২ ঘণ্টা) ও থ্রটলিং (১০ মিনিট) বাইপাস করে ফোর্স ফেচ করা
  Future<void> onProfileDistrictChanged(String newDistrict) async {
    final clean = newDistrict.trim().replaceAll(' জেলা', '');
    if (clean.isEmpty) return;
    _selectedDistrict = clean;
    await fetchWeather(clean, forceRefresh: true);
  }
}
