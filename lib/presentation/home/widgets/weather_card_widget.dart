import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:lottie/lottie.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/bangla_number_converter.dart';
import '../../../core/utils/district_data.dart';
import '../../../data/services/firebase_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/weather_provider.dart';
import '../../../data/models/weather_info_model.dart';

class WeatherCardWidget extends StatefulWidget {
  const WeatherCardWidget({super.key});

  @override
  State<WeatherCardWidget> createState() => _WeatherCardWidgetState();
}

class _WeatherCardWidgetState extends State<WeatherCardWidget> {
  String? _lastSyncedDistrict;
  String? _activeUid;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userDocSubscription;
  int _selectedForecastIndex = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _initRealtimeDistrictListener();
  }

  @override
  void dispose() {
    _userDocSubscription?.cancel();
    super.dispose();
  }

  void _initRealtimeDistrictListener() {
    try {
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final user = authProvider.user;
      final uid = user?.uid;

      // ১. ইনিশিয়াল প্রোফাইল জেলা চেক ও বাইন্ডিং
      final profileDistrict = user?.district?.trim().replaceAll(' জেলা', '');
      if (profileDistrict != null &&
          profileDistrict.isNotEmpty &&
          _lastSyncedDistrict == null) {
        _lastSyncedDistrict = profileDistrict;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            Provider.of<WeatherProvider>(context, listen: false)
                .setInitialDistrict(profileDistrict);
          }
        });
      }

      // ২. ফায়ারস্টোরে বর্তমান ইউজারের (currentUser) ডকুমেন্টে রিয়েল-টাইম লিসেনার
      if (uid != null &&
          uid.isNotEmpty &&
          !uid.startsWith('guest_') &&
          FirebaseService.isFirebaseInitialized &&
          _activeUid != uid) {
        _activeUid = uid;
        _userDocSubscription?.cancel();
        _userDocSubscription = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .snapshots()
            .listen(
          (snapshot) {
            try {
              if (snapshot.exists && snapshot.data() != null) {
                final data = snapshot.data()!;
                final firestoreDistrict =
                    (data['district'] as String?)?.trim().replaceAll(' জেলা', '');
                if (firestoreDistrict != null &&
                    firestoreDistrict.isNotEmpty &&
                    _lastSyncedDistrict != firestoreDistrict) {
                  _lastSyncedDistrict = firestoreDistrict;
                  // জেলা পরিবর্তন হয়েছে! ২ ঘণ্টার ক্যাশ ও ১০ মিনিট থ্রটলিং বাইপাস করে সাথে সাথে ফোর্স API কল
                  if (mounted) {
                    Provider.of<WeatherProvider>(context, listen: false)
                        .onProfileDistrictChanged(firestoreDistrict);
                  }
                }
              }
            } catch (snapErr) {
              debugPrint('User district snapshot processing error: $snapErr');
            }
          },
          onError: (err) {
            debugPrint('User district listener error: $err');
          },
        );
      }
    } catch (e) {
      debugPrint('Real-time district listener init notice: $e');
    }
  }

  void _showDistrictPickerSheet(BuildContext context, WeatherProvider weatherProvider) {
    final allDistricts = BangladeshLocationData.divisionDistricts.values
        .expand((list) => list)
        .toList()
      ..sort();
    String searchQuery = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filtered = searchQuery.trim().isEmpty
                ? allDistricts
                : allDistricts.where((d) => d.contains(searchQuery.trim())).toList();

            return Container(
              height: MediaQuery.of(ctx).size.height * 0.7,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: Column(
                children: [
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'জেলা নির্বাচন করুন',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  TextField(
                    onChanged: (v) => setModalState(() => searchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'জেলার নাম লিখুন...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, idx) {
                        final dist = filtered[idx];
                        final isCurrent = dist == weatherProvider.currentDistrict;
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.location_on_rounded,
                            color: isCurrent ? AppColors.primary : Colors.grey,
                          ),
                          title: Text(
                            dist,
                            style: TextStyle(
                              fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                              color: isCurrent ? AppColors.primaryDark : AppColors.textPrimary,
                            ),
                          ),
                          trailing: isCurrent
                              ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
                              : null,
                          onTap: () {
                            Navigator.pop(ctx);
                            weatherProvider.changeDistrict(dist, forceRefresh: true);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final weatherProvider = Provider.of<WeatherProvider>(context);
    final authProvider = Provider.of<AuthProvider>(context);
    final currentUid = authProvider.user?.uid;

    // যদি ইউজার লগইন স্টেট বা ইউআইডি পরিবর্তন হয়, রিয়েল-টাইম লিসেনার সক্রিয় করা
    if (currentUid != _activeUid) {
      _initRealtimeDistrictListener();
    }

    // লোকাল ফলব্যাক সিঙ্ক (গেস্ট বা ক্যাশড প্রোফাইলের ক্ষেত্রে)
    final localDistrict = authProvider.user?.district?.trim().replaceAll(' জেলা', '');
    if (localDistrict != null &&
        localDistrict.isNotEmpty &&
        _lastSyncedDistrict != null &&
        _lastSyncedDistrict != localDistrict) {
      _lastSyncedDistrict = localDistrict;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          weatherProvider.onProfileDistrictChanged(localDistrict);
        }
      });
    }

    final bool isLocationOff = weatherProvider.isLocationDisabled;
    final bool isWeatherPending = !isLocationOff && weatherProvider.weatherInfo == null;
    final weather = isLocationOff
        ? WeatherInfoModel(
            district: 'লোকেশন চালু নেই',
            currentTemp: 0.0,
            feelsLike: 0.0,
            humidity: 0,
            rainProbability: 0,
            windSpeedKmH: 0.0,
            conditionBn: 'লোকেশন চালু নেই',
            farmingAdvice: 'সঠিক আবহাওয়া ও কৃষি পরামর্শ পেতে লোকেশন চালু করুন।',
            fiveDayForecast: List.generate(
              5,
              (i) => DailyForecast(
                dayNameBn: i == 0 ? 'আজ' : 'দিন ${BanglaNumberConverter.toBangla((i + 1).toString())}',
                dateBn: '',
                conditionBn: 'লোকেশন চালু নেই',
                tempMax: 0.0,
                tempMin: 0.0,
                rainProbability: 0,
                iconCode: 'sunny',
              ),
            ),
            fetchedAt: DateTime.now(),
          )
        : (weatherProvider.weatherInfo ??
            WeatherInfoModel(
              district: 'লোকেশন লোড হচ্ছে...',
              currentTemp: 0.0,
              feelsLike: 0.0,
              humidity: 0,
              rainProbability: 0,
              windSpeedKmH: 0.0,
              conditionBn: 'ওয়েদার লোড হচ্ছে...',
              farmingAdvice: 'আবহাওয়া ও কৃষি পরামর্শ লোড হচ্ছে...',
              fiveDayForecast: List.generate(
                5,
                (i) => DailyForecast(
                  dayNameBn: i == 0 ? 'আজ' : 'দিন ${BanglaNumberConverter.toBangla((i + 1).toString())}',
                  dateBn: '',
                  conditionBn: 'ওয়েদার লোড হচ্ছে...',
                  tempMax: 0.0,
                  tempMin: 0.0,
                  rainProbability: 0,
                  iconCode: 'sunny',
                ),
              ),
              fetchedAt: DateTime.now(),
            ));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ১. অ্যানিমেশন + দুপাশে ওয়েদার ডেটা (100% Responsive LayoutBuilder)
          LayoutBuilder(
            builder: (context, constraints) {
              final double animSize = (constraints.maxWidth * 0.34).clamp(108.0, 165.0);
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (weather.rainProbability > 0 ||
                      weather.conditionBn.contains('বৃষ্টি') ||
                      weather.conditionBn.contains('ঝড়') ||
                      weather.conditionBn.toLowerCase().contains('rain'))
                    Positioned.fill(
                      child: IgnorePointer(
                        child: _buildRainFallingOverlay(),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // বাম পাশে: লোকেশন, রিফ্রেশ, তাপমাত্রা ও অবস্থা
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => _showDistrictPickerSheet(context, weatherProvider),
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Padding(
                                        padding: EdgeInsets.only(top: 2),
                                        child: Icon(Icons.location_on_rounded, color: AppColors.primary, size: 15),
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          isLocationOff
                                              ? 'লোকেশন চালু নেই'
                                              : (isWeatherPending ? 'লোকেশন লোড হচ্ছে...' : weather.district),
                                          softWrap: true,
                                          style: const TextStyle(
                                            color: Color(0xFF1B5E20),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            height: 1.25,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (isLocationOff) ...[
                                const SizedBox(height: 4),
                                InkWell(
                                  onTap: () => weatherProvider.determinePositionAndFetchWeather(),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F766E),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.location_searching_rounded, size: 12, color: Colors.white),
                                        SizedBox(width: 4),
                                        Text(
                                          'লোকেশন চালু করুন',
                                          style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 6),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            isLocationOff
                                                ? '০০'
                                                : (isWeatherPending
                                                    ? '--'
                                                    : BanglaNumberConverter.toBangla(weather.currentTemp.toStringAsFixed(0))),
                                            style: const TextStyle(
                                              fontSize: 36,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF1E293B),
                                              height: 1.0,
                                              letterSpacing: -1,
                                            ),
                                          ),
                                          const Text(
                                            '°সে',
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      onTap: weatherProvider.isLoading
                                          ? null
                                          : () => weatherProvider.manualRefresh(context),
                                      borderRadius: BorderRadius.circular(20),
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          gradient: const LinearGradient(
                                            colors: [Color(0xFF2E7D32), Color(0xFF43A047)],
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                          ),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white.withOpacity(0.45), width: 1.2),
                                          boxShadow: [
                                            BoxShadow(
                                              color: const Color(0xFF2E7D32).withOpacity(0.32),
                                              blurRadius: 8,
                                              spreadRadius: 1,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Center(
                                          child: weatherProvider.isLoading
                                              ? const SizedBox(
                                                  width: 15,
                                                  height: 15,
                                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                                )
                                              : const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _buildAnimatedWeatherIcon(weather.conditionBn, size: 15),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      weather.conditionBn,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                weatherProvider.lastUpdatedFormatted,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF64748B),
                                  height: 1.3,
                                ),
                              ),
                              Text(
                                isLocationOff
                                    ? 'অ্যাকুরেসি: ০০ মিটার'
                                    : (weatherProvider.accuracyMeters != null
                                        ? 'অ্যাকুরেসি: ${toBanglaDigits(weatherProvider.accuracyMeters!.round())} মিটার'
                                        : 'অ্যাকুরেসি: --'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF64748B),
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // সেন্টার: Lottie অ্যানিমেশন
                        SizedBox(
                          width: animSize,
                          height: animSize,
                          child: Lottie.asset(
                            'assets/animation/home animation.json',
                            fit: BoxFit.contain,
                            repeat: true,
                            errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
                          ),
                        ),

                        // ডান পাশে: আর্দ্রতা, বৃষ্টির সম্ভাবনা ও বাতাস
                        Expanded(
                          flex: 3,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildOverlayMetricPill(
                                  icon: Icons.opacity_rounded,
                                  iconColor: const Color(0xFF0288D1),
                                  label: 'আর্দ্রতা',
                                  value: isLocationOff ? '০০%' : (isWeatherPending ? '--%' : '${BanglaNumberConverter.toBangla(weather.humidity)}%'),
                                ),
                                const SizedBox(height: 6),
                                _buildOverlayMetricPill(
                                  icon: Icons.water_drop_outlined,
                                  iconColor: const Color(0xFF00897B),
                                  label: 'বৃষ্টি',
                                  value: isLocationOff ? '০০%' : (isWeatherPending ? '--%' : '${BanglaNumberConverter.toBangla(weather.rainProbability)}%'),
                                ),
                                const SizedBox(height: 6),
                                _buildOverlayMetricPill(
                                  icon: Icons.air_rounded,
                                  iconColor: const Color(0xFF5C6BC0),
                                  label: 'বাতাস',
                                  value: isLocationOff ? '০০ কিমি/ঘ' : (isWeatherPending ? '-- কিমি/ঘ' : '${BanglaNumberConverter.toBangla(weather.windSpeedKmH.toStringAsFixed(0))} কিমি/ঘ'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 4),

          // ২. সাইড-স্ক্রোল লম্বা কালারিং ৫-দিনের পূর্বাভাস কার্ড (আজকের কার্ড সিলেক্টেড + ক্লিক করলে পপআপ)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: List.generate(weather.fiveDayForecast.length, (index) {
                final f = weather.fiveDayForecast[index];
                final bool isToday = (index == 0);
                final bool isSelected = (index == _selectedForecastIndex);
                final condLower = f.conditionBn.toLowerCase();
                final bool isRain = f.rainProbability >= 20 || condLower.contains('বৃষ্টি') || condLower.contains('বজ্র');
                final bool isCold = f.tempMin <= 20 || condLower.contains('শীত') || condLower.contains('কুয়াশা');
                final bool isSunny = condLower.contains('রোদ') || condLower.contains('পরিষ্কার');

                LinearGradient cardGradient;
                Color cardBorderColor;
                Color cardShadowColor;

                if (isSelected) {
                  // ==========================================
                  // সিলেক্টেড কার্ড (Deep/Vibrant Weather Gradient + Glowing Border + Elevation)
                  // ==========================================
                  if (isRain) {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFF0284C7), Color(0xFF0F766E)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                    cardShadowColor = const Color(0x500284C7);
                  } else if (isSunny) {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                    cardShadowColor = const Color(0x50F59E0B);
                  } else if (condLower.contains('মেঘ')) {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFF475569), Color(0xFF334155)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                    cardShadowColor = const Color(0x40334155);
                  } else {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFF2563EB), Color(0xFF7C3AED)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    );
                    cardShadowColor = const Color(0x502563EB);
                  }
                  cardBorderColor = Colors.white.withOpacity(0.55);
                } else {
                  // ==========================================
                  // আনসিলেক্টেড কার্ডসমূহ (Soft Coloring Weather-Vibes Gradient)
                  // ==========================================
                  if (isRain) {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFFF0F9FF), Color(0xFFBAE6FD)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    );
                    cardBorderColor = const Color(0xFF7DD3FC);
                    cardShadowColor = const Color(0x1A0284C7);
                  } else if (isCold) {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFFECFEFF), Color(0xFFA5F3FC)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    );
                    cardBorderColor = const Color(0xFF67E8F9);
                    cardShadowColor = const Color(0x1A0891B2);
                  } else if (condLower.contains('মেঘ')) {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFFEEF2FF), Color(0xFFC7D2FE)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    );
                    cardBorderColor = const Color(0xFFA5B4FC);
                    cardShadowColor = const Color(0x1A6366F1);
                  } else {
                    cardGradient = const LinearGradient(
                      colors: [Color(0xFFFFFBEB), Color(0xFFFDE68A)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    );
                    cardBorderColor = const Color(0xFFFCD34D);
                    cardShadowColor = const Color(0x1AF59E0B);
                  }
                }

                // তারিখ হিসাব (আজকের দিন + index)
                final cardDate = DateTime.now().add(Duration(days: index));
                const bdMonthShort = ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'];
                final String dateStr = '${BanglaNumberConverter.toBangla(cardDate.day.toString())} ${bdMonthShort[cardDate.month - 1]}';

                // পিল ব্যাজ টেক্সট ও কালার
                String pillText = 'অনুকূল আবহাওয়া';
                Color pillBg = const Color(0xFFECFDF5);
                Color pillBorder = const Color(0xFFA7F3D0);
                Color pillTextColor = const Color(0xFF047857);

                if (isSelected) {
                  pillText = isToday ? 'আজকের আবহাওয়া' : (isRain ? 'বৃষ্টি ${f.rainProbability}%' : (isCold ? 'শীতল আবহাওয়া' : 'অনুকূল আবহাওয়া'));
                  pillBg = Colors.white.withOpacity(0.25);
                  pillBorder = Colors.white.withOpacity(0.45);
                  pillTextColor = Colors.white;
                } else {
                  if (isRain) {
                    pillText = 'বৃষ্টি ${f.rainProbability}%';
                    pillBg = const Color(0xFFECFEFF);
                    pillBorder = const Color(0xFFA5F3FC);
                    pillTextColor = const Color(0xFF0E7490);
                  } else if (isCold) {
                    pillText = 'শীতল আবহাওয়া';
                    pillBg = const Color(0xFFEFF6FF);
                    pillBorder = const Color(0xFFBFDBFE);
                    pillTextColor = const Color(0xFF1D4ED8);
                  } else if (condLower.contains('মেঘ')) {
                    pillText = 'আংশিক মেঘলা';
                    pillBg = const Color(0xFFEEF2FF);
                    pillBorder = const Color(0xFFC7D2FE);
                    pillTextColor = const Color(0xFF4338CA);
                  } else {
                    pillText = 'অনুকূল আবহাওয়া';
                    pillBg = const Color(0xFFFEF3C7);
                    pillBorder = const Color(0xFFFDE68A);
                    pillTextColor = const Color(0xFFB45309);
                  }
                }

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _selectedForecastIndex = index;
                    });
                    _showWeatherDetailDialog(context, f, weather, index);
                  },
                  child: Container(
                    width: 118,
                    margin: EdgeInsets.only(
                      left: index == 0 ? 0 : 9,
                      right: index == weather.fiveDayForecast.length - 1 ? 0 : 0,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 9),
                    decoration: BoxDecoration(
                      gradient: cardGradient,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: cardBorderColor, width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: cardShadowColor,
                          blurRadius: isSelected ? 14 : 8,
                          offset: Offset(0, isSelected ? 5 : 3),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // বারের নাম
                        Text(
                          f.dayNameBn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? Colors.white : const Color(0xFF0F172A),
                            letterSpacing: -0.2,
                          ),
                        ),
                        // তারিখ
                        Text(
                          dateStr,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isSelected ? Colors.white.withOpacity(0.85) : const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 5),

                        // ৩ডি-স্টাইল ওয়েদার আইকন
                        _buildAnimatedWeatherIcon(
                          f.conditionBn,
                          size: 26,
                          fallbackColor: isSelected ? Colors.white : null,
                        ),
                        const SizedBox(height: 5),

                        // তাপমাত্রা রেঞ্জ (বাংলা সংখ্যা ০-৯)
                        Text(
                          isLocationOff
                              ? '০০°~০০°সে'
                              : (isWeatherPending
                                  ? '--°~--°সে'
                                  : '${toBanglaDigits(f.tempMin.toInt())}°~${toBanglaDigits(f.tempMax.toInt())}°সে'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? Colors.white : const Color(0xFF0F172A),
                            letterSpacing: 0.1,
                          ),
                        ),
                        const SizedBox(height: 2),

                        // কন্ডিশন
                        Text(
                          isLocationOff ? 'লোকেশন চালু নেই' : (isWeatherPending ? 'ওয়েদার লোড হচ্ছে...' : f.conditionBn),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isSelected ? Colors.white.withOpacity(0.95) : const Color(0xFF334155),
                          ),
                        ),

                        // বাতাসের গতি
                        Text(
                          isLocationOff
                              ? 'বাতাস: ০০ কিমি/ঘ'
                              : (isWeatherPending
                                  ? 'বাতাস: -- কিমি/ঘ'
                                  : 'বাতাস: ${toBanglaDigits(weather.windSpeedKmH.toInt())} কিমি/ঘ'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: isSelected ? Colors.white.withOpacity(0.85) : const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 6),

                        // কালারিং পিল ব্যাজ (Pill Badge)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                          decoration: BoxDecoration(
                            color: pillBg,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: pillBorder),
                          ),
                          child: Center(
                            child: Text(
                              isLocationOff ? '০০%' : (isWeatherPending ? 'ওয়েদার লোড হচ্ছে...' : pillText),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: pillTextColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  /// বিস্তারিত ওয়েদার পপআপ (Global Popup + কালারিং হেডিং বার)
  void _showWeatherDetailDialog(
    BuildContext context,
    DailyForecast forecast,
    WeatherInfoModel weather,
    int index,
  ) {
    final bool isToday = (index == 0);
    final cardDate = DateTime.now().add(Duration(days: index));
    const bdMonths = ['জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'];
    final String fullDateStr = '${BanglaNumberConverter.toBangla(cardDate.day.toString())} ${bdMonths[cardDate.month - 1]} ${BanglaNumberConverter.toBangla(cardDate.year.toString())}';

    final condLower = forecast.conditionBn.toLowerCase();
    LinearGradient headerGradient = const LinearGradient(
      colors: [Color(0xFF0F766E), Color(0xFF0D9488)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    if (condLower.contains('বৃষ্টি') || condLower.contains('বজ্র')) {
      headerGradient = const LinearGradient(
        colors: [Color(0xFF0284C7), Color(0xFF0F766E)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    } else if (condLower.contains('রোদ') || condLower.contains('পরিষ্কার')) {
      headerGradient = const LinearGradient(
        colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    } else if (condLower.contains('মেঘ')) {
      headerGradient = const LinearGradient(
        colors: [Color(0xFF475569), Color(0xFF334155)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
    }

    final String highlightText = isToday
        ? 'সূর্যোদয় সকাল 6:08 মিনিটে'
        : (condLower.contains('বৃষ্টি')
            ? 'বৃষ্টির সম্ভাবনা রয়েছে, প্রয়োজনীয় সতর্কতা নিন'
            : 'অনুকূল আবহাওয়ায় ফসলের স্বাভাবিক বৃদ্ধি অব্যাহত থাকবে');

    showDialog(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.55),
      builder: (dialogCtx) => BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 440),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.22),
                  blurRadius: 32,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // কালারিং হেডিং বার
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                    decoration: BoxDecoration(gradient: headerGradient),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.cloud_queue_rounded, color: Colors.white, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'বিস্তারিত আবহাওয়া',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              Text(
                                weather.district,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withOpacity(0.9),
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.of(dialogCtx, rootNavigator: true).pop(),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // মডাল বডি
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // টপ ইনফো: বার ও পূর্ণ তারিখ
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  forecast.dayNameBn,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  fullDateStr,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isToday ? const Color(0xFFECFDF5) : const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isToday ? const Color(0xFFA7F3D0) : const Color(0xFFC7D2FE),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: isToday ? const Color(0xFF10B981) : const Color(0xFF6366F1),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    isToday ? 'আজকের আবহাওয়া' : 'পূর্বাভাস',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: isToday ? const Color(0xFF047857) : const Color(0xFF4338CA),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        // সেন্টার হিরো ভিজ্যুয়াল
                        const SizedBox(height: 14),
                        _buildAnimatedWeatherIcon(forecast.conditionBn, size: 54),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isToday
                                  ? BanglaNumberConverter.toBangla(weather.currentTemp.toInt().toString())
                                  : BanglaNumberConverter.toBangla(forecast.tempMax.toInt().toString()),
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const Text(
                              '°সে',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          forecast.conditionBn,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF334155),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.info_outline_rounded, size: 14, color: Color(0xFF0F766E)),
                              const SizedBox(width: 5),
                              Text(
                                highlightText,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // ২×৩ বিস্তারিত মেট্রিক গ্রিড
                        const SizedBox(height: 14),
                        GridView.count(
                          crossAxisCount: 2,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 2.3,
                          children: [
                            _buildDialogMetricItem(
                              icon: Icons.wb_twilight_rounded,
                              iconBg: const Color(0xFFFEF3C7),
                              iconColor: const Color(0xFFD97706),
                              label: 'সূর্যোদয়',
                              value: _formatAstroTimeBn(forecast.sunrise),
                            ),
                            _buildDialogMetricItem(
                              icon: Icons.nightlight_round,
                              iconBg: const Color(0xFFEDE9FE),
                              iconColor: const Color(0xFF7C3AED),
                              label: 'সূর্যাস্ত',
                              value: _formatAstroTimeBn(forecast.sunset),
                            ),
                            _buildDialogMetricItem(
                              icon: Icons.thermostat_rounded,
                              iconBg: const Color(0xFFFEE2E2),
                              iconColor: const Color(0xFFDC2626),
                              label: 'তাপমাত্রা',
                              value: '${toBanglaDigits(forecast.tempMin.toInt())}°~${toBanglaDigits(forecast.tempMax.toInt())}°সে',
                            ),
                            _buildDialogMetricItem(
                              icon: Icons.air_rounded,
                              iconBg: const Color(0xFFE0E7FF),
                              iconColor: const Color(0xFF4F46E5),
                              label: 'বাতাস',
                              value: '${toBanglaDigits(weather.windSpeedKmH.toInt())} কিমি/ঘ',
                            ),
                            _buildDialogMetricItem(
                              icon: Icons.opacity_rounded,
                              iconBg: const Color(0xFFE0F2FE),
                              iconColor: const Color(0xFF0284C7),
                              label: 'আর্দ্রতা',
                              value: '${toBanglaDigits(weather.humidity)}%',
                            ),
                            _buildDialogMetricItem(
                              icon: Icons.water_drop_rounded,
                              iconBg: const Color(0xFFCCFBF1),
                              iconColor: const Color(0xFF0F766E),
                              label: 'বৃষ্টির সম্ভাবনা',
                              value: '${toBanglaDigits(forecast.rainProbability)}%',
                            ),
                          ],
                        ),

                        // ক্লোজ বাটন
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton(
                            onPressed: () => Navigator.of(dialogCtx, rootNavigator: true).pop(),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F766E),
                              elevation: 0,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text(
                              'ঠিক আছে / বন্ধ করুন',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatAstroTimeBn(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return '--';
    final upper = clean.toUpperCase();
    String formatted = clean
        .replaceAll(RegExp(r'\s*AM\b', caseSensitive: false), ' ভোর')
        .replaceAll(RegExp(r'\s*PM\b', caseSensitive: false), ' বিকাল');
    if (!upper.contains('AM') && !upper.contains('PM')) {
      formatted = clean;
    }
    return toBanglaDigits(formatted);
  }

  Widget _buildDialogMetricItem({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: iconColor, size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// ভাসমান ওভারলে মেট্রিক পিল
  Widget _buildOverlayMetricPill({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor, size: 12),
          const SizedBox(width: 4),
          Text(
            '$label ',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: Color(0xFF64748B),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1E293B),
            ),
          ),
        ],
      ),
    );
  }

  IconData _getWeatherIcon(String condition) {
    final lower = condition.toLowerCase();
    if (lower.contains('rain') || lower.contains('বৃষ্টি')) {
      return Icons.water_drop_rounded;
    }
    if (lower.contains('cloud') || lower.contains('মেঘলা')) {
      return Icons.cloud_rounded;
    }
    if (lower.contains('thunder') || lower.contains('ঝড়') || lower.contains('তুফান')) {
      return Icons.thunderstorm_rounded;
    }
    return Icons.wb_sunny_rounded;
  }

  /// সময়-ভিত্তিক ডাইনামিক গ্রিটিং ব্যাজ উইজেট
  Widget _buildDynamicGreetingBadge() {
    final hour = DateTime.now().hour;
    final greeting = _getDynamicGreeting(hour);
    final icon = _getGreetingIcon(hour);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFC8E6C9),
          width: 0.9,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1B5E20).withOpacity(0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: const Color(0xFF2E7D32),
          ),
          const SizedBox(width: 4.5),
          Text(
            greeting,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1B5E20),
              letterSpacing: 0.2,
              shadows: [
                Shadow(
                  color: Colors.white,
                  offset: Offset(0, 1),
                  blurRadius: 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// সময় অনুযায়ী ডাইনামিক গ্রিটিং টেক্সট নির্বাচন
  String _getDynamicGreeting(int hour) {
    if (hour >= 6 && hour < 12) {
      return 'শুভ সকাল';
    } else if (hour >= 12 && hour < 16) {
      return 'শুভ অপরাহ্ণ';
    } else if (hour >= 16 && hour < 18) {
      return 'শুভ বিকেল';
    } else if (hour >= 18 && hour < 20) {
      return 'শুভ সন্ধ্যা';
    } else {
      return 'শুভ রাত্রি';
    }
  }

  /// গ্রিটিং আইকন নির্বাচন
  IconData _getGreetingIcon(int hour) {
    if (hour >= 6 && hour < 12) {
      return Icons.wb_sunny_rounded;
    } else if (hour >= 12 && hour < 16) {
      return Icons.light_mode_rounded;
    } else if (hour >= 16 && hour < 18) {
      return Icons.wb_twilight_rounded;
    } else if (hour >= 18 && hour < 20) {
      return Icons.nights_stay_rounded;
    } else {
      return Icons.bedtime_rounded;
    }
  }

  /// কন্ডিশন অনুযায়ী লটি অ্যানিমেশন অ্যাসেট পাথ (sun.json, cloud.json, rain.json)
  String _getWeatherLottieAsset(String condition) {
    final lower = condition.toLowerCase();
    if (lower.contains('rain') || lower.contains('বৃষ্টি') || lower.contains('ঝড়') || lower.contains('তুফান')) {
      return 'assets/animation/rain.json';
    }
    if (lower.contains('cloud') || lower.contains('মেঘলা') || lower.contains('কুয়াশা')) {
      return 'assets/animation/cloud.json';
    }
    return 'assets/animation/sun.json';
  }

  /// কন্ডিশন অনুযায়ী আইকন কালার
  Color _getWeatherIconColor(String condition) {
    final lower = condition.toLowerCase();
    if (lower.contains('rain') || lower.contains('বৃষ্টি')) {
      return const Color(0xFF0288D1);
    }
    if (lower.contains('cloud') || lower.contains('মেঘলা')) {
      return const Color(0xFF78909C);
    }
    if (lower.contains('thunder') || lower.contains('ঝড়')) {
      return const Color(0xFF5E35B1);
    }
    return const Color(0xFFF59E0B);
  }

  /// ২. ওয়েদার পূর্বাভাসে অ্যানিমেটেড আইকন উইজেট (Lottie with fallback)
  Widget _buildAnimatedWeatherIcon(String condition, {double size = 20, Color? fallbackColor}) {
    final lottiePath = _getWeatherLottieAsset(condition);
    final iconData = _getWeatherIcon(condition);
    final color = fallbackColor ?? _getWeatherIconColor(condition);

    return SizedBox(
      width: size,
      height: size,
      child: Lottie.asset(
        lottiePath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        repeat: true,
        errorBuilder: (context, error, stackTrace) => Icon(
          iconData,
          color: color,
          size: size * 0.85,
        ),
      ),
    );
  }

  /// ৩. রেইন ওভারলে অ্যানিমেশন লেয়ার (Conditional Rain Falling Effect)
  Widget _buildRainFallingOverlay() {
    return Stack(
      children: [
        Positioned.fill(
          child: Lottie.asset(
            'assets/animation/rain_overlay.json',
            fit: BoxFit.cover,
            repeat: true,
            errorBuilder: (context, error, stackTrace) {
              return Lottie.asset(
                'assets/animation/rain.json',
                fit: BoxFit.cover,
                repeat: true,
                errorBuilder: (context, error2, stackTrace2) {
                  return const _RainFallingParticlesWidget();
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// ফ্লাটার নেটিভ রেইন পার্টিকেল ইফেক্ট উইজেট (স্মুথ ফলব্যাক অ্যানিমেশন)
class _RainFallingParticlesWidget extends StatefulWidget {
  const _RainFallingParticlesWidget();

  @override
  State<_RainFallingParticlesWidget> createState() => _RainFallingParticlesWidgetState();
}

class _RainFallingParticlesWidgetState extends State<_RainFallingParticlesWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          size: Size.infinite,
          painter: _RainParticlesPainter(_controller.value),
        );
      },
    );
  }
}

class _RainParticlesPainter extends CustomPainter {
  final double animationValue;
  static final List<({double x, double speed, double length, double opacity})> _drops = List.generate(
    28,
    (i) => (
      x: (i * 0.037 + 0.02) % 1.0,
      speed: 0.8 + ((i * 7) % 10) * 0.05,
      length: 12.0 + ((i * 3) % 8),
      opacity: 0.35 + ((i * 5) % 6) * 0.08,
    ),
  );

  _RainParticlesPainter(this.animationValue);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.3;

    for (final drop in _drops) {
      final yProgress = (animationValue * drop.speed + drop.x) % 1.0;
      final startY = yProgress * size.height;
      final startX = drop.x * size.width + (startY * 0.15);
      final endY = startY + drop.length;
      final endX = startX + (drop.length * 0.15);

      paint.color = const Color(0xFF64B5F6).withOpacity(drop.opacity);
      canvas.drawLine(Offset(startX, startY), Offset(endX, endY), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RainParticlesPainter oldDelegate) =>
      oldDelegate.animationValue != animationValue;
}
