import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
  bool _isOffline = false;
  bool _isShowingCached = false;
  double? _accuracyMeters;
  String _locationStatus = 'Waiting';
  Timer? _autoUpdateTimer;
  StreamSubscription<Position>? _positionStreamSub;
  StreamSubscription<ServiceStatus>? _serviceStatusSub;

  bool get isLocationDisabled => _isLocationDisabled;
  bool get isOffline => _isOffline;
  bool get isShowingCached => _isShowingCached;
  double? get accuracyMeters => _accuracyMeters ?? _weatherInfo?.accuracyMeters;
  String get locationStatus => _isOffline ? 'Offline' : (_isLocationDisabled ? 'Permission Required' : _locationStatus);
  WeatherInfoModel? get weatherInfo => _weatherInfo;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  String get selectedDistrict => _selectedDistrict;
  String get currentDistrict => _selectedDistrict;
  DateTime? get lastApiCallTime => _lastApiCallTime ?? WeatherService.lastApiCallTime ?? _weatherInfo?.fetchedAt;

  String get lastUpdatedFormatted {
    final dt = lastApiCallTime;
    if (dt == null) return 'শেষ আপডেট: --';
    int h = dt.hour;
    final m = dt.minute.toString().padLeft(2, '0');
    final ampm = h >= 12 ? 'PM' : 'AM';
    h = h % 12;
    if (h == 0) h = 12;
    return 'শেষ আপডেট: $h:$m $ampm';
  }

  WeatherProvider() {
    _initWeatherWithCacheAndLiveGps();
  }

  @override
  void dispose() {
    _autoUpdateTimer?.cancel();
    _positionStreamSub?.cancel();
    _serviceStatusSub?.cancel();
    super.dispose();
  }

  /// ০ মিলিসেকেন্ডে ইনস্ট্যান্ট ক্যাশ লোড এবং প্রতি ১০ মিনিটে ও লোকেশন পরিবর্তনে অটো-আপডেট
  Future<void> _initWeatherWithCacheAndLiveGps() async {
    bool isCacheFresh = false;
    try {
      final cached = await WeatherService.getLastValidGpsWeather();
      if (cached != null) {
        _weatherInfo = cached;
        _selectedDistrict = cached.district;
        _lastApiCallTime = cached.fetchedAt;
        _accuracyMeters = cached.accuracyMeters;
        _isLocationDisabled = false;
        _isShowingCached = true;
        _locationStatus = 'Updated';
        notifyListeners();

        if (cached.fetchedAt != null &&
            DateTime.now().difference(cached.fetchedAt!).inMinutes < 10) {
          isCacheFresh = true;
        }
      } else {
        _selectedDistrict = 'ওয়েদার লোড হচ্ছে...';
        _locationStatus = 'Waiting';
      }
    } catch (_) {}

    // লোকেশন সার্ভিস অন/অফ স্ট্যাটাস স্ট্রিম (বন্ধ করে আবার চালু করলে স্বয়ংক্রিয়ভাবে ডিটেক্ট করবে)
    _serviceStatusSub?.cancel();
    try {
      _serviceStatusSub = Geolocator.getServiceStatusStream().listen((status) {
        if (status == ServiceStatus.enabled) {
          _isLocationDisabled = false;
          _locationStatus = 'Waiting';
          notifyListeners();
          determinePositionAndFetchWeather();
        } else {
          _isLocationDisabled = true;
          _locationStatus = 'Permission Required';
          notifyListeners();
        }
      });
    } catch (_) {}

    // প্রতি ১০ মিনিটে (10 * 60 * 1000 ms) সাইলেন্টলি ব্যাকগ্রাউন্ডে ফ্রেশ GPS ও ওয়েদার আপডেট
    _autoUpdateTimer?.cancel();
    _autoUpdateTimer = Timer.periodic(const Duration(minutes: 10), (_) {
      refreshWeatherInBackground(forceIfElapsed: true);
    });

    if (isCacheFresh) {
      // ১০ মিনিটের কম হলে অযথা ডুপ্লিকেট API কল নয়; শুধু লোকেশন পারমিশন ও >= 500m মুভমেন্ট চেক ও লাইভ স্ট্রিম চালু
      try {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        final permission = await Geolocator.checkPermission();
        if (!serviceEnabled ||
            permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          _isLocationDisabled = true;
          _locationStatus = 'Permission Required';
          notifyListeners();
          return;
        }
        _startPositionStream();
        final lastPos = await Geolocator.getLastKnownPosition();
        if (lastPos != null &&
            WeatherService.hasSignificantLocationChange(
              lastPos.latitude,
              lastPos.longitude,
              _weatherInfo?.lat,
              _weatherInfo?.lon,
            )) {
          await fetchWeatherByCoords(lastPos.latitude, lastPos.longitude, null, lastPos.accuracy);
        }
      } catch (_) {}
      return;
    }

    await determinePositionAndFetchWeather();
  }

  void _startPositionStream() {
    if (_positionStreamSub != null) return;
    try {
      _positionStreamSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 100,
        ),
      ).listen(
        (Position pos) {
          // GPS Accuracy গার্ড: <= 50m থাকলে > 150m খারাপ রিডিং দিয়ে ওভাররাইট নয়
          if (_accuracyMeters != null && _accuracyMeters! <= 50 && pos.accuracy > 150) {
            return;
          }
          _accuracyMeters = pos.accuracy;
          final bool moved500m = WeatherService.hasSignificantLocationChange(
            pos.latitude,
            pos.longitude,
            _weatherInfo?.lat,
            _weatherInfo?.lon,
          );
          final lastCall = _lastApiCallTime ?? _weatherInfo?.fetchedAt;
          final bool tenMinElapsed = lastCall == null || DateTime.now().difference(lastCall).inMinutes >= 10;

          if (moved500m || tenMinElapsed) {
            fetchWeatherByCoords(pos.latitude, pos.longitude, null, pos.accuracy);
          } else {
            notifyListeners();
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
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
      _startPositionStream();
      if (_accuracyMeters == null || _accuracyMeters! > 50 || position.accuracy <= 150) {
        _accuracyMeters = position.accuracy;
        await fetchWeatherByCoords(position.latitude, position.longitude, null, position.accuracy);
      } else {
        _isLoading = false;
        notifyListeners();
      }
    } else {
      // জিপিএস ফিক্স হতে বিলম্ব বা সিগন্যাল ওয়ার্ম-আপের জন্য কখনোই লোকেশন বন্ধ দেখাবে না
      _isLoading = false;
      _locationStatus = _weatherInfo != null ? 'Updated' : 'Waiting';
      notifyListeners();
    }
  }

  Future<void> fetchWeatherByCoords(double lat, double lon, [String? locationName, double? accuracyMeters]) async {
    _isLocationDisabled = false;
    if (accuracyMeters != null) {
      _accuracyMeters = accuracyMeters;
    }
    if (_weatherInfo == null) {
      _selectedDistrict = (locationName != null && locationName.isNotEmpty) ? locationName : 'ওয়েদার লোড হচ্ছে...';
      _isLoading = true;
      _locationStatus = 'Waiting';
      _errorMessage = null;
      notifyListeners();
    }

    try {
      final info = await WeatherService.getWeatherForCoordinates(
        lat: lat,
        lon: lon,
        accuracyMeters: _accuracyMeters,
        locationName: locationName,
        forceRefresh: true,
      );
      _weatherInfo = info;
      _selectedDistrict = info.district;
      _lastApiCallTime = DateTime.now();
      _isLoading = false;
      _isOffline = false;
      _isShowingCached = false;
      _locationStatus = 'Updated';
      _errorMessage = null;
      notifyListeners();
    } on SocketException catch (_) {
      _isOffline = true;
      _isShowingCached = true;
      _locationStatus = 'Offline';
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isOffline = e.toString().contains('SocketException') || e.toString().contains('Failed host lookup');
      _isShowingCached = _weatherInfo != null;
      if (_isOffline) _locationStatus = 'Offline';
      _errorMessage = 'আবহাওয়ার তথ্য লোড করা যায়নি';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// অ্যাপে ফিরে এলে বা ১০ মিনিট পর স্ক্রিন ক্লিয়ার বা '০০০' না করে ব্যাকগ্রাউন্ডে ফ্রেশ ওয়েদার লোড
  Future<void> refreshWeatherInBackground({bool forceIfElapsed = false}) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _isLocationDisabled = true;
        _locationStatus = 'Permission Required';
        notifyListeners();
        return;
      }
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        _isLocationDisabled = true;
        _locationStatus = 'Permission Required';
        notifyListeners();
        return;
      }

      _isLocationDisabled = false;
      _startPositionStream();

      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 7),
          ),
        );
      } catch (_) {
        try {
          position = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 6),
            ),
          );
        } catch (_) {
          position = await Geolocator.getLastKnownPosition();
        }
      }

      if (position == null) return;

      // GPS Accuracy গার্ড: ভালো অ্যাকুরেসি (<= 50m) থাকলে খারাপ অ্যাকুরেসি (> 150m) দিয়ে ওভাররাইট নয়
      if (_accuracyMeters != null && _accuracyMeters! <= 50 && position.accuracy > 150) {
        return;
      }
      _accuracyMeters = position.accuracy;

      // ১০ মিনিটের কম ও অবস্থান >= 500m পরিবর্তন না হলে অযথা ডুপ্লিকেট API কল নয়
      final lastCall = _lastApiCallTime ?? _weatherInfo?.fetchedAt;
      final bool isTimeFresh = _weatherInfo != null &&
          lastCall != null &&
          DateTime.now().difference(lastCall).inMinutes < 10;
      final bool isLocationChanged = WeatherService.hasSignificantLocationChange(
        position.latitude,
        position.longitude,
        _weatherInfo?.lat,
        _weatherInfo?.lon,
      );

      if (!forceIfElapsed && isTimeFresh && !isLocationChanged) {
        notifyListeners();
        return;
      }

      // প্যারালাল ফেচ (Nominatim Reverse Geocoding + Secure WeatherAPI Proxy একসাথে)
      final info = await WeatherService.getWeatherForCoordinates(
        lat: position.latitude,
        lon: position.longitude,
        accuracyMeters: _accuracyMeters,
        forceRefresh: true,
      );
      _weatherInfo = info;
      _selectedDistrict = info.district;
      _lastApiCallTime = DateTime.now();
      _isLocationDisabled = false;
      _isOffline = false;
      _isShowingCached = false;
      _locationStatus = 'Updated';
      notifyListeners();
    } on SocketException catch (_) {
      _isOffline = true;
      _isShowingCached = _weatherInfo != null;
      _locationStatus = 'Offline';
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

  /// ম্যানুয়াল রিফ্রেশ মেথড (কাস্টম লোগো ডায়ালগ ও ১ ঘণ্টার থ্রটলিং প্রটেকশন সহ)
  Future<void> manualRefresh(BuildContext context) async {
    final now = DateTime.now();
    DateTime? lastCall = _lastApiCallTime ?? WeatherService.lastApiCallTime ?? _weatherInfo?.fetchedAt;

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

    // কন্ডিশন ২: ১ ঘণ্টা পার হলে নতুনভাবে লাইভ GPS ও Weather API কল করে ডেটা আপডেট করা
    if (_weatherInfo == null) {
      _isLoading = true;
      notifyListeners();
    }

    try {
      final isServiceEnabled = await Geolocator.isLocationServiceEnabled();
      if (isServiceEnabled) {
        await determinePositionAndFetchWeather();
      } else {
        _isLocationDisabled = true;
        _isLoading = false;
        notifyListeners();
        return;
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
    // সবসময় রিয়েল লাইভ GPS লোকেশন ব্যবহৃত হবে; প্রোফাইল বা ডেমো জেলা দিয়ে ওভাররাইড হবে না
    if (_weatherInfo == null) {
      determinePositionAndFetchWeather();
    }
  }

  void changeDistrict(String district, {bool forceRefresh = false}) =>
      updateDistrict(district, forceRefresh: forceRefresh);

  void setInitialDistrict(String district, {bool forceRefresh = false}) {
    if (_weatherInfo == null) {
      determinePositionAndFetchWeather();
    }
  }

  /// প্রোফাইল জেলা পরিবর্তন হলেও লাইভ GPS লোকেশন অক্ষত রাখা
  Future<void> onProfileDistrictChanged(String newDistrict) async {
    if (_weatherInfo == null) {
      await determinePositionAndFetchWeather();
    }
  }
}
