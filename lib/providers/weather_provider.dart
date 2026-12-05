import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../core/utils/bangla_number_converter.dart';
import '../data/models/weather_info_model.dart';
import '../data/services/weather_service.dart';

class WeatherProvider extends ChangeNotifier with WidgetsBindingObserver {
  WeatherInfoModel? _weatherInfo;
  bool _isLoading = false;
  String? _errorMessage;
  String _selectedDistrict = 'লোকেশন লোড হচ্ছে...';
  DateTime? _lastApiCallTime;

  bool _isLocationDisabled = false;
  bool _isOffline = false;
  bool _isShowingCached = false;
  double? _accuracyMeters;
  String _locationStatus = 'অপেক্ষা করছে';
  Timer? _autoUpdateTimer;
  StreamSubscription<Position>? _positionStreamSub;
  StreamSubscription<ServiceStatus>? _serviceStatusSub;

  bool get isLocationDisabled => _isLocationDisabled;
  bool get isOffline => _isOffline;
  bool get isShowingCached => _isShowingCached;
  double? get accuracyMeters => _accuracyMeters ?? _weatherInfo?.accuracyMeters;
  String get locationStatus => _isOffline ? 'অফলাইন' : (_isLocationDisabled ? 'অনুমতি প্রয়োজন' : _locationStatus);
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
    final ampm = h >= 12 ? 'অপরাহ্ণ' : 'পূর্বাহ্ণ';
    h = h % 12;
    if (h == 0) h = 12;
    return 'শেষ আপডেট: ${toBanglaDigits(h)}:${toBanglaDigits(m)} $ampm';
  }

  WeatherProvider() {
    WidgetsBinding.instance.addObserver(this);
    _initWeatherWithCacheAndLiveGps();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refreshWeatherInBackground();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoUpdateTimer?.cancel();
    _positionStreamSub?.cancel();
    _serviceStatusSub?.cancel();
    super.dispose();
  }

  /// ০ মিলিসেকেন্ডে ইনস্ট্যান্ট ক্যাশ লোড এবং ১ ঘণ্টা ওয়েদার / ১০ মিনিট লোকেশন ক্যাশ নীতিমালা
  Future<void> _initWeatherWithCacheAndLiveGps() async {
    bool isWeatherFresh = false;
    bool isLocationFresh = false;
    try {
      // আগে ডিভাইস/ব্রাউজারের লোকেশন সার্ভিস ও পারমিশন চেক: বন্ধ/ডিনাইড থাকলে পুরোনো ক্যাশ দেখাবে না
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      final permission = await Geolocator.checkPermission();
      if (!serviceEnabled ||
          permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _isLocationDisabled = true;
        _weatherInfo = null;
        _accuracyMeters = null;
        _selectedDistrict = 'লোকেশন চালু নেই';
        _locationStatus = 'অনুমতি প্রয়োজন';
        _isLoading = false;
        notifyListeners();
      } else {
        final cached = await WeatherService.getLastValidGpsWeather();
        isWeatherFresh = await WeatherService.isWeatherCacheFresh();
        isLocationFresh = await WeatherService.isLocationCacheFresh();

        if (cached != null) {
          _weatherInfo = cached;
          _selectedDistrict = cached.district;
          _lastApiCallTime = await WeatherService.getWeatherLastUpdatedAt() ?? cached.fetchedAt;
          _accuracyMeters = cached.accuracyMeters;
          _isLocationDisabled = false;
          _isShowingCached = true;
          _locationStatus = 'আপডেট হয়েছে';
          notifyListeners();
        } else {
          _selectedDistrict = 'লোকেশন লোড হচ্ছে...';
          _locationStatus = 'অপেক্ষা করছে';
        }
      }
    } catch (_) {}

    // লোকেশন সার্ভিস অন/অফ স্ট্যাটাস স্ট্রিম (বন্ধ করে আবার চালু করলে স্বয়ংক্রিয়ভাবে ডিটেক্ট ও অটো-লোড করবে)
    _serviceStatusSub?.cancel();
    if (!kIsWeb) {
      try {
        _serviceStatusSub = Geolocator.getServiceStatusStream().listen((status) {
          if (status == ServiceStatus.enabled) {
            _isLocationDisabled = false;
            _isLoading = true;
            _selectedDistrict = 'লোকেশন লোড হচ্ছে...';
            _locationStatus = 'অপেক্ষা করছে';
            notifyListeners();
            determinePositionAndFetchWeather(forceRefresh: true);
          } else {
            _isLocationDisabled = true;
            _weatherInfo = null;
            _accuracyMeters = null;
            _selectedDistrict = 'লোকেশন চালু নেই';
            _locationStatus = 'অনুমতি প্রয়োজন';
            notifyListeners();
          }
        });
      } catch (_) {}
    }

    _autoUpdateTimer?.cancel();
    _autoUpdateTimer = null;

    if (_isLocationDisabled) {
      await determinePositionAndFetchWeather();
      return;
    }

    // যদি ওয়েদার (< ১ ঘণ্টা) ও লোকেশন (< ১০ মিনিট) উভয়ই ফ্রেশ থাকে, কোনো GPS বা API কল নয়
    if (_weatherInfo != null && isWeatherFresh && isLocationFresh) {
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

  Future<void> determinePositionAndFetchWeather({bool forceRefresh = false}) async {
    if (!forceRefresh && _weatherInfo != null) {
      final weatherFresh = await WeatherService.isWeatherCacheFresh();
      final locationFresh = await WeatherService.isLocationCacheFresh();
      if (weatherFresh && locationFresh) {
        return;
      }
    }

    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _isLocationDisabled = true;
      _isLoading = false;
      _weatherInfo = null;
      _accuracyMeters = null;
      _selectedDistrict = 'লোকেশন চালু নেই';
      _locationStatus = 'অনুমতি প্রয়োজন';
      notifyListeners();
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _isLocationDisabled = true;
        _isLoading = false;
        _weatherInfo = null;
        _accuracyMeters = null;
        _selectedDistrict = 'লোকেশন চালু নেই';
        _locationStatus = 'অনুমতি প্রয়োজন';
        notifyListeners();
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _isLocationDisabled = true;
      _isLoading = false;
      _weatherInfo = null;
      _accuracyMeters = null;
      _selectedDistrict = 'লোকেশন চালু নেই';
      _locationStatus = 'অনুমতি প্রয়োজন';
      notifyListeners();
      return;
    }

    // লোকেশন সার্ভিস ও পারমিশন অন আছে — কোনো অবস্থাতেই ভুয়া লোকেশন দেখাবে না
    _isLocationDisabled = false;
    if (_weatherInfo == null) {
      _isLoading = true;
      notifyListeners();
    }

    // ১ম ধাপ (সুপার-ফাস্ট): আগে getLastKnownPosition() থাকলে সাথে সাথে প্যারালাল API কল
    Position? position;
    try {
      position = await Geolocator.getLastKnownPosition();
    } catch (_) {}

    if (position != null) {
      _accuracyMeters = position.accuracy;
      await _fetchWeatherByCoordsInternal(
        position.latitude,
        position.longitude,
        accuracyMeters: position.accuracy,
        forceRefresh: forceRefresh,
      );
      _startPositionStream();
      // ব্যাকগ্রাউন্ডে হাই-অ্যাকুরেসি GPS চেক ও ক্যাশ আপডেট
      unawaited(_refreshHighAccuracyGpsInBackground());
      return;
    }

    // ২য় ধাপ: getLastKnownPosition না থাকলে সরাসরি High/Best Accuracy GPS দিয়ে রিয়েল কোঅর্ডিনেট নেওয়া
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } catch (_) {
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 6),
          ),
        );
      } catch (_) {
        try {
          position = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 5),
            ),
          );
        } catch (_) {}
      }
    }

    if (position != null) {
      _startPositionStream();
      if (_accuracyMeters == null || _accuracyMeters! > 50 || position.accuracy <= 150) {
        _accuracyMeters = position.accuracy;
        await _fetchWeatherByCoordsInternal(
          position.latitude,
          position.longitude,
          accuracyMeters: position.accuracy,
          forceRefresh: forceRefresh,
        );
      } else {
        _isLoading = false;
        notifyListeners();
      }
      // ব্যাকগ্রাউন্ডে হাই-অ্যাকুরেসি GPS দিয়ে সাইলেন্ট আপডেট
      if (position.accuracy > 50) {
        unawaited(_refreshHighAccuracyGpsInBackground());
      }
    } else {
      // জিপিএস ফিক্স হতে বিলম্ব বা সিগন্যাল ওয়ার্ম-আপের জন্য কোনো ভুয়া লোকেশন দেখানো হবে না
      _isLoading = false;
      _locationStatus = _weatherInfo != null ? 'আপডেট হয়েছে' : 'অপেক্ষা করছে';
      if (_weatherInfo == null) {
        _selectedDistrict = 'লোকেশন লোড হচ্ছে...';
      }
      notifyListeners();
    }
  }

  /// ব্যাকগ্রাউন্ডে হাই-অ্যাকুরেসি GPS পেয়ে চুপচাপ SharedPreferences-এ আপডেট
  Future<void> _refreshHighAccuracyGpsInBackground() async {
    try {
      final highPos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 10),
        ),
      );
      final moved = WeatherService.hasSignificantLocationChange(
        highPos.latitude,
        highPos.longitude,
        _weatherInfo?.lat,
        _weatherInfo?.lon,
      );
      final betterAccuracy = _accuracyMeters == null || highPos.accuracy < _accuracyMeters!;
      if (moved || betterAccuracy) {
        _accuracyMeters = highPos.accuracy;
        await fetchWeatherByCoords(highPos.latitude, highPos.longitude, null, highPos.accuracy);
      }
    } catch (_) {}
  }

  Future<void> fetchWeatherByCoords(
    double lat,
    double lon, [
    String? locationName,
    double? accuracyMeters,
  ]) {
    return _fetchWeatherByCoordsInternal(
      lat,
      lon,
      locationName: locationName,
      accuracyMeters: accuracyMeters,
      forceRefresh: false,
    );
  }

  Future<void> _fetchWeatherByCoordsInternal(
    double lat,
    double lon, {
    String? locationName,
    double? accuracyMeters,
    bool forceRefresh = false,
  }) async {
    _isLocationDisabled = false;
    if (accuracyMeters != null) {
      _accuracyMeters = accuracyMeters;
    }
    if (_weatherInfo == null) {
      _selectedDistrict = (locationName != null && locationName.isNotEmpty) ? locationName : 'লোকেশন লোড হচ্ছে...';
      _isLoading = true;
      _locationStatus = 'অপেক্ষা করছে';
      _errorMessage = null;
      notifyListeners();
    }

    try {
      final info = await WeatherService.getWeatherForCoordinates(
        lat: lat,
        lon: lon,
        accuracyMeters: _accuracyMeters,
        locationName: locationName,
        forceRefresh: forceRefresh,
      );
      _weatherInfo = info;
      _selectedDistrict = info.district;
      _lastApiCallTime = await WeatherService.getWeatherLastUpdatedAt() ?? info.fetchedAt ?? DateTime.now();
      _isLoading = false;
      _isOffline = false;
      _isShowingCached = false;
      _locationStatus = 'আপডেট হয়েছে';
      _errorMessage = null;
      notifyListeners();
    } on SocketException catch (_) {
      _isOffline = true;
      _isShowingCached = true;
      _locationStatus = 'অফলাইন';
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isOffline = e.toString().contains('SocketException') || e.toString().contains('Failed host lookup');
      _isShowingCached = _weatherInfo != null;
      if (_isOffline) _locationStatus = 'অফলাইন';
      _errorMessage = 'আবহাওয়ার তথ্য লোড করা যায়নি';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// অ্যাপে ফিরে এলে বা পেইজ পরিবর্তনে ১ ঘণ্টা ওয়েদার ও ১০ মিনিট লোকেশন ক্যাশ নীতিমালা অনুযায়ী চেক
  Future<void> refreshWeatherInBackground({bool forceIfElapsed = false}) async {
    try {
      if (!forceIfElapsed && _weatherInfo != null) {
        final weatherFresh = await WeatherService.isWeatherCacheFresh();
        final locationFresh = await WeatherService.isLocationCacheFresh();
        if (weatherFresh && locationFresh) {
          return;
        }
      }
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _isLocationDisabled = true;
        _weatherInfo = null;
        _accuracyMeters = null;
        _selectedDistrict = 'লোকেশন চালু নেই';
        _locationStatus = 'অনুমতি প্রয়োজন';
        notifyListeners();
        return;
      }
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        _isLocationDisabled = true;
        _weatherInfo = null;
        _accuracyMeters = null;
        _selectedDistrict = 'লোকেশন চালু নেই';
        _locationStatus = 'অনুমতি প্রয়োজন';
        notifyListeners();
        return;
      }

      final wasLocationDisabled = _isLocationDisabled;
      _isLocationDisabled = false;
      _startPositionStream();

      // আগে লোকেশন বন্ধ ছিল এবং এখন পুনরায় চালু হয়েছে -> অটো-রিকভারি
      if (wasLocationDisabled || _weatherInfo == null) {
        _isLoading = true;
        _selectedDistrict = 'লোকেশন লোড হচ্ছে...';
        _locationStatus = 'অপেক্ষা করছে';
        notifyListeners();
        await determinePositionAndFetchWeather(forceRefresh: true);
        return;
      }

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
      _locationStatus = 'আপডেট হয়েছে';
      notifyListeners();
    } on SocketException catch (_) {
      _isOffline = true;
      _isShowingCached = _weatherInfo != null;
      _locationStatus = 'অফলাইন';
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

  /// ম্যানুয়াল রিফ্রেশ মেথড (পপআপ ছাড়াই আইকন স্পিন করে সাইলেন্টলি ডেটা আপডেট)
  Future<void> manualRefresh(BuildContext context) async {
    _isLoading = true;
    notifyListeners();

    try {
      final isServiceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!isServiceEnabled) {
        _isLocationDisabled = true;
        _weatherInfo = null;
        _accuracyMeters = null;
        _selectedDistrict = 'লোকেশন চালু নেই';
        _isLoading = false;
        notifyListeners();
        return;
      }
      await determinePositionAndFetchWeather(forceRefresh: true);
    } catch (_) {
      _isLoading = false;
      notifyListeners();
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
