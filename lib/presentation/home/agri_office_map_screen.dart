import 'dart:convert';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/utils/bangla_number_converter.dart';
import '../../data/services/auth_service.dart';
import '../../global_popup/global_popup.dart';
import '../../providers/auth_provider.dart';
import '../../services/bd_geo_api_service.dart';

/// কৃষি অফিস – Bangladesh Verified Agriculture Office Location Map (Leaflet.js + MarkerCluster WebView)
class AgriOfficeMapScreen extends StatefulWidget {
  const AgriOfficeMapScreen({super.key});

  @override
  State<AgriOfficeMapScreen> createState() => _AgriOfficeMapScreenState();
}

class _AgriOfficeMapScreenState extends State<AgriOfficeMapScreen> {
  WebViewController? _webController;
  final MapController _flutterMapController = MapController();
  bool _isWebViewReady = false;
  LatLng _webMapCenter = const LatLng(23.685, 90.3563);
  double _webMapZoom = 7.0;

  List<BdGeoItem> _divisions = [];
  List<BdGeoItem> _districts = [];
  List<BdGeoItem> _upazilas = [];

  String? _selectedDivisionId;
  String? _selectedDistrictId;
  String _selectedUpazilaId = 'all';

  bool _isLoadingGeo = true;
  String? _geoError;

  double? _userLat;
  double? _userLng;

  // Cached Firestore Stream (created ONLY in initState / district change, never inside build)
  Stream<QuerySnapshot<Map<String, dynamic>>>? _officesStream;

  // Latest filtered offices from StreamBuilder for instant click lookup
  List<Map<String, dynamic>> _latestFilteredOffices = [];
  String _lastSyncedJson = '';
  final Map<String, List<double>> _geoFocusCache = {};

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _initWebView();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initGeoAndProfile();
    });
  }

  void _initWebView() {
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFE8F5E9))
      ..addJavaScriptChannel(
        'AgriOfficeBridge',
        onMessageReceived: (JavaScriptMessage message) {
          _handleJsBridgeMessage(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _isWebViewReady = true;
            _syncMapToWebView(force: true);
            if (_userLat != null && _userLng != null) {
              _webController?.runJavaScript(
                'window.setUserLocation(${_userLat!}, ${_userLng!});',
              );
            }
          },
        ),
      )
      ..loadHtmlString(_buildLeafletHtml());
  }

  void _handleJsBridgeMessage(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Map && data['type'] == 'officeClick') {
        final id = (data['id'] ?? '').toString();
        final office = _latestFilteredOffices.firstWhere(
          (o) => (o['_docId'] == id || o['officeId'] == id),
          orElse: () => {},
        );
        if (office.isNotEmpty && mounted) {
          _showOfficeDetailsSheet(office);
        }
      }
    } catch (e) {
      debugPrint('AgriOfficeBridge parse error: $e');
    }
  }

  Future<void> _initGeoAndProfile({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() {
        _isLoadingGeo = true;
        _geoError = null;
      });
      GlobalPopup.showLoading(
        context,
        message: 'কৃষি অফিসের তথ্য লোড হচ্ছে...',
      );
    }

    try {
      final results = await Future.wait([
        BdGeoApiService.getDivisions(forceRefresh: forceRefresh),
        BdGeoApiService.getAllDistricts(forceRefresh: forceRefresh),
      ]);

      final divs = results[0];
      final allDists = results[1];

      // Read existing User Profile (division, district, upazila)
      String? profDist;
      String? profUpa;
      try {
        final authProv = Provider.of<AuthProvider>(context, listen: false);
        var user = authProv.user;
        if (user == null || user.uid.startsWith('guest_')) {
          user = await AuthService().loadCachedUser();
        }
        if (user != null) {
          profDist = user.district;
          profUpa = user.upazila;
        } else {
          final fbUser = fb_auth.FirebaseAuth.instance.currentUser;
          if (fbUser != null && !fbUser.isAnonymous) {
            final doc = await FirebaseFirestore.instance
                .collection('users')
                .doc(fbUser.uid)
                .get();
            if (doc.exists && doc.data() != null) {
              profDist = doc.data()!['district']?.toString();
              profUpa = doc.data()!['upazila']?.toString();
            }
          }
        }
      } catch (_) {}

      BdGeoItem? matchedDist;
      if (profDist != null && profDist.trim().isNotEmpty) {
        matchedDist = await BdGeoApiService.findDistrictByName(profDist);
      }
      matchedDist ??= allDists.firstWhere(
        (d) => d.name.toLowerCase() == 'dhaka',
        orElse: () => allDists.isNotEmpty
            ? allDists.first
            : const BdGeoItem(id: '47', name: 'Dhaka', bnName: 'ঢাকা'),
      );

      final upas = await BdGeoApiService.getUpazilasByDistrict(
        matchedDist.id,
        forceRefresh: forceRefresh,
      );

      String matchedUpaId = 'all';
      if (profUpa != null && profUpa.trim().isNotEmpty) {
        final matchedUpa =
            await BdGeoApiService.findUpazilaByName(matchedDist.id, profUpa);
        if (matchedUpa != null) {
          matchedUpaId = matchedUpa.id;
        }
      }

      if (!mounted) return;
      setState(() {
        _divisions = divs;
        _districts = allDists;
        _upazilas = upas;
        _selectedDivisionId = matchedDist?.parentId;
        _selectedDistrictId = matchedDist?.id;
        _selectedUpazilaId = matchedUpaId;
        _isLoadingGeo = false;
      });

      if (_selectedDistrictId != null) {
        _updateDistrictStream(_selectedDistrictId!);
        final distName = matchedDist.name;
        final upaObj = _upazilas.where((u) => u.id == _selectedUpazilaId).firstOrNull;
        if (upaObj != null) {
          _autoZoomToArea('${upaObj.name}, $distName, Bangladesh', 13);
        } else {
          _autoZoomToArea('$distName, Bangladesh', 11);
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingGeo = false;
        _geoError = 'বিভাগ ও জেলা লোড করা যায়নি। ইন্টারনেট সংযোগ পরীক্ষা করুন।';
      });
      GlobalPopup.hideLoading(context);
      GlobalPopup.error(
        context,
        title: 'নেটওয়ার্ক ত্রুটি',
        message: 'বিভাগ ও জেলার তথ্য লোড করা যায়নি। আবার চেষ্টা করুন।',
        useRootNavigator: true,
      );
    } finally {
      if (mounted) {
        GlobalPopup.hideLoading(context);
      }
    }
  }

  void _updateDistrictStream(String districtId) {
    setState(() {
      _officesStream = FirebaseFirestore.instance
          .collection('agriculture_offices')
          .where('districtId', isEqualTo: districtId)
          .limit(50)
          .snapshots();
    });
  }

  void _flyToMap(double lat, double lng, double zoom) {
    if (!mounted) return;
    if (kIsWeb) {
      _webMapCenter = LatLng(lat, lng);
      _webMapZoom = zoom;
      try {
        _flutterMapController.move(_webMapCenter, _webMapZoom);
      } catch (_) {}
      return;
    }
    if (_isWebViewReady) {
      _webController?.runJavaScript(
        'window.flyToArea($lat, $lng, ${zoom.round()});',
      );
    }
  }

  Future<void> _autoZoomToArea(String query, int zoom) async {
    try {
      final key = query.trim().toLowerCase();
      if (_geoFocusCache.containsKey(key)) {
        final coords = _geoFocusCache[key]!;
        _flyToMap(coords[0], coords[1], zoom.toDouble());
        return;
      }
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search?format=json&countrycodes=bd&limit=1&q=${Uri.encodeComponent(query)}',
      );
      final res = await http.get(uri, headers: {
        'User-Agent': 'KrishiKothaApp/1.0',
      }).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final list = jsonDecode(res.body);
        if (list is List && list.isNotEmpty) {
          final lat = double.tryParse(list[0]['lat']?.toString() ?? '');
          final lng = double.tryParse(list[0]['lon']?.toString() ?? '');
          if (lat != null && lng != null) {
            _geoFocusCache[key] = [lat, lng];
            _flyToMap(lat, lng, zoom.toDouble());
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _onDivisionChanged(String? divId) async {
    if (divId == null || divId.isEmpty) return;
    setState(() {
      _selectedDivisionId = divId;
      _isLoadingGeo = true;
    });
    GlobalPopup.showLoading(context, message: 'কৃষি অফিসের তথ্য লোড হচ্ছে...');
    try {
      final dists = await BdGeoApiService.getDistrictsByDivision(divId);
      if (!mounted) return;
      setState(() {
        _districts = dists;
        _isLoadingGeo = false;
      });
      if (dists.isNotEmpty) {
        await _onDistrictChanged(dists.first.id);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingGeo = false);
      GlobalPopup.hideLoading(context);
      GlobalPopup.error(
        context,
        title: 'ত্রুটি',
        message: 'জেলা লোড করা যায়নি।',
        useRootNavigator: true,
      );
    } finally {
      if (mounted) GlobalPopup.hideLoading(context);
    }
  }

  Future<void> _onDistrictChanged(String? distId) async {
    if (distId == null || distId.isEmpty) return;
    setState(() {
      _selectedDistrictId = distId;
      _selectedUpazilaId = 'all';
      _upazilas = [];
    });
    _updateDistrictStream(distId);
    final distObj = _districts.where((d) => d.id == distId).firstOrNull;
    if (distObj != null) {
      _autoZoomToArea('${distObj.name}, Bangladesh', 11);
    }
    try {
      final upas = await BdGeoApiService.getUpazilasByDistrict(distId);
      if (mounted) {
        setState(() => _upazilas = upas);
      }
    } catch (_) {}
  }

  void _onUpazilaChanged(String? upaId) {
    setState(() {
      _selectedUpazilaId = upaId ?? 'all';
    });
    _syncMapToWebView(force: true);
    if (_selectedUpazilaId != 'all') {
      final upaObj = _upazilas.where((u) => u.id == _selectedUpazilaId).firstOrNull;
      final distObj = _districts.where((d) => d.id == _selectedDistrictId).firstOrNull;
      if (upaObj != null && distObj != null) {
        _autoZoomToArea('${upaObj.name}, ${distObj.name}, Bangladesh', 13);
      }
    } else {
      final distObj = _districts.where((d) => d.id == _selectedDistrictId).firstOrNull;
      if (distObj != null) {
        _autoZoomToArea('${distObj.name}, Bangladesh', 11);
      }
    }
  }

  Future<void> _locateUser() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          GlobalPopup.warning(
            context,
            title: 'লোকেশন বন্ধ আছে',
            message: 'আপনার ফোনের GPS / Location চালু করলে নিকটস্থ কৃষি অফিসের দূরত্ব দেখাবে।',
            useRootNavigator: true,
          );
        }
        return;
      }

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          GlobalPopup.warning(
            context,
            title: 'লোকেশন অনুমতি প্রয়োজন',
            message: 'দূরত্ব দেখতে লোকেশন অনুমতি চালু করুন। অনুমতি ছাড়াও আপনি ম্যাপ ব্রাউজ করতে পারবেন।',
            useRootNavigator: true,
          );
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      if (!mounted) return;
      setState(() {
        _userLat = pos.latitude;
        _userLng = pos.longitude;
      });
      if (kIsWeb) {
        _flyToMap(pos.latitude, pos.longitude, 12.0);
      } else if (_isWebViewReady) {
        await _webController?.runJavaScript(
          'window.setUserLocation(${pos.latitude}, ${pos.longitude});',
        );
      }
    } catch (_) {
      if (mounted) {
        GlobalPopup.warning(
          context,
          title: 'জিপিএস ত্রুটি',
          message: 'বর্তমান অবস্থান পাওয়া যায়নি। তবে ম্যাপে অফিস খোঁজা চালিয়ে যেতে পারবেন।',
          useRootNavigator: true,
        );
      }
    }
  }

  void _syncMapToWebView({bool force = false}) {
    if (kIsWeb) {
      if (_latestFilteredOffices.isNotEmpty && _lastSyncedJson.isEmpty) {
        final first = _latestFilteredOffices.first;
        final lat = (first['latitude'] as num?)?.toDouble();
        final lng = (first['longitude'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          _lastSyncedJson = 'web_synced_${_latestFilteredOffices.length}';
          _flyToMap(lat, lng, 11.0);
        }
      }
      return;
    }
    if (!_isWebViewReady) return;
    final payload = _latestFilteredOffices.map((o) {
      return {
        'id': o['_docId'] ?? o['officeId'] ?? '',
        'officeName': o['officeName'] ?? '',
        'officeType': o['officeType'] ?? 'কৃষি অফিস',
        'upazila': o['upazila'] ?? o['upazilaBnName'] ?? '',
        'district': o['district'] ?? o['districtBnName'] ?? '',
        'latitude': o['latitude'],
        'longitude': o['longitude'],
      };
    }).toList();
    final encoded = jsonEncode(payload);
    if (!force && encoded == _lastSyncedJson) return;
    _lastSyncedJson = encoded;
    _webController?.runJavaScript('window.updateOffices($encoded);');
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  Future<void> _callPhone(String phone) async {
    final clean = phone.trim();
    if (clean.isEmpty) {
      GlobalPopup.warning(
        context,
        title: 'ফোন নম্বর নেই',
        message: 'এই অফিসের ফোন নম্বর যুক্ত করা হয়নি।',
        useRootNavigator: true,
      );
      return;
    }
    final uri = Uri(scheme: 'tel', path: clean);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else if (mounted) {
      GlobalPopup.error(
        context,
        title: 'কল করা যায়নি',
        message: 'ফোন ডায়ালার ওপেন করা যায়নি: $clean',
        useRootNavigator: true,
      );
    }
  }

  Future<void> _openDirections(double lat, double lng) async {
    final googleUri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng',
    );
    if (await canLaunchUrl(googleUri)) {
      await launchUrl(googleUri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      GlobalPopup.error(
        context,
        title: 'ম্যাপ খোলা যায়নি',
        message: 'ডিরেকশন দেখানোর জন্য ম্যাপ অ্যাপ ওপেন করা যায়নি।',
        useRootNavigator: true,
      );
    }
  }

  String _getOfficerPhotoUrl(Map<String, dynamic> o) {
    final raw = (o['officerPhotoUrl'] ??
            o['officerPhoto'] ??
            o['photoUrl'] ??
            o['imageUrl'] ??
            '')
        .toString()
        .trim();
    return raw;
  }

  int? _parseTimeToMinutes(String raw) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)?$', caseSensitive: false)
        .firstMatch(raw.trim());
    if (m == null) return null;
    var h = int.tryParse(m.group(1) ?? '');
    final min = int.tryParse(m.group(2) ?? '');
    if (h == null || min == null) return null;
    final ap = (m.group(3) ?? '').toUpperCase();
    if (ap == 'PM' && h < 12) h += 12;
    if (ap == 'AM' && h == 12) h = 0;
    return h * 60 + min;
  }

  String? _isOfficeOpenNowBd(Map<String, dynamic> sched) {
    final openTime = (sched['openTime'] ?? '').toString().trim();
    final closeTime = (sched['closeTime'] ?? '').toString().trim();
    if (openTime.isEmpty || closeTime.isEmpty) return null;

    final bdNow = DateTime.now().toUtc().add(const Duration(hours: 6));
    const dayNamesBn = [
      'সোমবার',
      'মঙ্গলবার',
      'বুধবার',
      'বৃহস্পতিবার',
      'শুক্রবার',
      'শনিবার',
      'রবিবার',
    ];
    final todayBn = dayNamesBn[bdNow.weekday - 1];
    final openDays = (sched['openDays'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];
    if (openDays.isNotEmpty && !openDays.contains(todayBn)) {
      return 'closed';
    }
    final openMin = _parseTimeToMinutes(openTime);
    final closeMin = _parseTimeToMinutes(closeTime);
    if (openMin == null || closeMin == null) return null;
    final curMin = bdNow.hour * 60 + bdNow.minute;
    return (curMin >= openMin && curMin <= closeMin) ? 'open' : 'closed';
  }

  Widget _buildScheduleSection(Map<String, dynamic> o, {bool compact = false}) {
    final rawSched = o['officeSchedule'] ?? o['schedule'];
    final sched = rawSched is Map ? Map<String, dynamic>.from(rawSched) : null;
    final hasSched = sched != null &&
        sched['hasSchedule'] == true &&
        (sched['openTime'] ?? '').toString().trim().isNotEmpty &&
        (sched['closeTime'] ?? '').toString().trim().isNotEmpty;

    if (!hasSched) {
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF5F7F5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFCFD8DC)),
        ),
        child: const Row(
          children: [
            Icon(Icons.access_time_rounded, size: 15, color: Color(0xFF78909C)),
            SizedBox(width: 6),
            Text(
              'কোন সিডিউল এড নেই',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF78909C),
              ),
            ),
          ],
        ),
      );
    }

    final openTime = sched['openTime'].toString().trim();
    final closeTime = sched['closeTime'].toString().trim();
    final status = _isOfficeOpenNowBd(sched);
    final openDays = (sched['openDays'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final closedDays = (sched['closedDays'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final customNote = (sched['customNote'] ?? '').toString().trim();

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAF7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFDCEDC8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.access_time_rounded, size: 15, color: Color(0xFF1B5E20)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'খোলা: $openTime — বন্ধ: $closeTime',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1B5E20),
                  ),
                ),
              ),
              if (status != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: status == 'open'
                        ? const Color(0xFFE8F5E9)
                        : const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: status == 'open'
                              ? const Color(0xFF2E7D32)
                              : const Color(0xFFE53935),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        status == 'open' ? 'এখন খোলা' : 'এখন বন্ধ',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: status == 'open'
                              ? const Color(0xFF1B5E20)
                              : const Color(0xFFC62828),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (!compact && openDays.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: openDays
                  .map((d) => _badge(d, const Color(0xFFE8F5E9), const Color(0xFF1B5E20)))
                  .toList(),
            ),
          ],
          if (!compact && closedDays.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: closedDays
                  .map((d) => _badge('বন্ধ: $d', const Color(0xFFFFEBEE), const Color(0xFFC62828)))
                  .toList(),
            ),
          ],
          if (!compact && customNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              customNote,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF546E7A)),
            ),
          ],
        ],
      ),
    );
  }

  void _showOfficeDetailsSheet(Map<String, dynamic> o) {
    final lat = (o['latitude'] as num).toDouble();
    final lng = (o['longitude'] as num).toDouble();
    final officeName = (o['officeName'] ?? '').toString();
    final officeType = (o['officeType'] ?? 'কৃষি অফিস').toString();
    final division =
        (o['division'] ?? o['divisionBnName'] ?? o['divisionName'] ?? '-')
            .toString();
    final district =
        (o['district'] ?? o['districtBnName'] ?? o['districtName'] ?? '-')
            .toString();
    final upazila =
        (o['upazila'] ?? o['upazilaBnName'] ?? o['upazilaName'] ?? '-')
            .toString();
    final address =
        (o['address'] ?? o['fullAddress'] ?? 'ঠিকানা উল্লেখ নেই').toString();
    final phone = (o['phone'] ?? o['phoneNumber'] ?? o['officerPhone'] ?? '').toString();
    final officerName = (o['officerName'] ?? '').toString();
    final officerDesignation = (o['officerDesignation'] ?? '').toString();
    final officerPhotoUrl = _getOfficerPhotoUrl(o);

    final distanceText = (_userLat != null && _userLng != null)
        ? '${toBanglaDigits(_haversineKm(_userLat!, _userLng!, lat, lng).toStringAsFixed(1))} কিমি দূরে'
        : 'লোকেশন চালু করলে দূরত্ব দেখাবে';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Text(
                officeName,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1B5E20),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _badge(officeType, const Color(0xFFE8F5E9), const Color(0xFF2E7D32)),
                  _badge('✔ যাচাইকৃত', const Color(0xFFE8F5E9), const Color(0xFF1B5E20)),
                ],
              ),
              if (officerName.isNotEmpty || officerPhotoUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F8E9),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFC8E6C9)),
                  ),
                  child: Row(
                    children: [
                      ClipOval(
                        child: officerPhotoUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: officerPhotoUrl,
                                width: 52,
                                height: 52,
                                fit: BoxFit.cover,
                                placeholder: (_, __) => Container(
                                  width: 52,
                                  height: 52,
                                  color: const Color(0xFFC8E6C9),
                                  child: const Icon(Icons.person_rounded, color: Color(0xFF1B5E20)),
                                ),
                                errorWidget: (_, __, ___) => Container(
                                  width: 52,
                                  height: 52,
                                  color: const Color(0xFFC8E6C9),
                                  child: const Icon(Icons.person_rounded, color: Color(0xFF1B5E20)),
                                ),
                              )
                            : Container(
                                width: 52,
                                height: 52,
                                color: const Color(0xFFC8E6C9),
                                child: const Icon(Icons.person_rounded, color: Color(0xFF1B5E20), size: 28),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              officerName.isNotEmpty ? officerName : 'দায়িত্বপ্রাপ্ত কৃষি কর্মকর্তা',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1B5E20),
                              ),
                            ),
                            if (officerDesignation.isNotEmpty)
                              Text(
                                officerDesignation,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF455A64),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.near_me_rounded, size: 17, color: Color(0xFF0288D1)),
                  const SizedBox(width: 6),
                  Text(
                    distanceText,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0288D1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAF7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8E2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'বিভাগ: $division • জেলা: $district • উপজেলা: $upazila',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF37474F),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'ঠিকানা: $address',
                      style: const TextStyle(fontSize: 13, color: Color(0xFF455A64)),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'ফোন: ${phone.isNotEmpty ? phone : 'নেই'}',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1B5E20),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _callPhone(phone);
                      },
                      icon: const Icon(Icons.phone_rounded, size: 18),
                      label: const Text('কল করুন'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1B5E20),
                        side: const BorderSide(color: Color(0xFF2E7D32)),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openDirections(lat, lng);
                      },
                      icon: const Icon(Icons.directions_rounded, size: 18),
                      label: const Text('দিকনির্দেশনা'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00897B),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'অফিস খোলা ও বন্ধের সময়সূচি',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1B5E20),
                ),
              ),
              _buildScheduleSection(o, compact: false),
            ],
          ),
        );
      },
    );
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F4),
      body: Column(
        children: [
          // Colorful Gradient Topbar
          Container(
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 8,
              left: 12,
              right: 12,
              bottom: 12,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1B5E20), Color(0xFF00897B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black12,
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back_ios_new_rounded,
                      color: Colors.white, size: 20),
                ),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'কৃষি অফিস খুঁজুন',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'যাচাইকৃত সরকারি কৃষি অফিস ও মানচিত্র',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _initGeoAndProfile(forceRefresh: true),
                  tooltip: 'রিফ্রেশ করুন',
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                ),
              ],
            ),
          ),

          // Compact Filter Bar (Division / District / Upazila)
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: _isLoadingGeo
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF2E7D32),
                        ),
                      ),
                      SizedBox(width: 10),
                      Text('জেলা ও উপজেলা লোড হচ্ছে...',
                          style: TextStyle(fontSize: 13)),
                    ],
                  )
                : _geoError != null
                    ? Row(
                        children: [
                          Expanded(
                            child: Text(
                              _geoError!,
                              style: const TextStyle(
                                  color: Colors.red, fontSize: 12.5),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                _initGeoAndProfile(forceRefresh: true),
                            child: const Text('পুনরায় চেষ্টা করুন'),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: _dropdownBox(
                              value: _divisions.any((d) => d.id == _selectedDivisionId)
                                  ? _selectedDivisionId
                                  : null,
                              hint: 'বিভাগ',
                              items: _divisions
                                  .map((d) => DropdownMenuItem(
                                        value: d.id,
                                        child: Text(d.bnName,
                                            overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: _onDivisionChanged,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _dropdownBox(
                              value: _districts.any((d) => d.id == _selectedDistrictId)
                                  ? _selectedDistrictId
                                  : null,
                              hint: 'জেলা',
                              items: _districts
                                  .map((d) => DropdownMenuItem(
                                        value: d.id,
                                        child: Text(d.bnName,
                                            overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: _onDistrictChanged,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _dropdownBox(
                              value: (_selectedUpazilaId == 'all' ||
                                      _upazilas.any((u) => u.id == _selectedUpazilaId))
                                  ? _selectedUpazilaId
                                  : 'all',
                              hint: 'উপজেলা',
                              items: [
                                const DropdownMenuItem(
                                  value: 'all',
                                  child: Text('সকল উপজেলা',
                                      overflow: TextOverflow.ellipsis),
                                ),
                                ..._upazilas.map((u) => DropdownMenuItem(
                                      value: u.id,
                                      child: Text(u.bnName,
                                          overflow: TextOverflow.ellipsis),
                                    )),
                              ],
                              onChanged: _onUpazilaChanged,
                            ),
                          ),
                        ],
                      ),
          ),

          // Map + StreamBuilder List
          Expanded(
            child: _officesStream == null
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFF2E7D32)),
                  )
                : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: _officesStream,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: Text(
                              'কৃষি অফিসের তথ্য লোড করতে সমস্যা হয়েছে।',
                              style: TextStyle(color: Colors.red),
                            ),
                          ),
                        );
                      }

                      final docs = snapshot.data?.docs ?? [];
                      final filtered = <Map<String, dynamic>>[];

                      for (final doc in docs) {
                        final d = doc.data();
                        final isVerified = d['verified'] == true;
                        final lat = (d['latitude'] as num?)?.toDouble();
                        final lng = (d['longitude'] as num?)?.toDouble();
                        final isValidGps = lat != null &&
                            lng != null &&
                            lat >= 20.3 &&
                            lat <= 26.7 &&
                            lng >= 88.0 &&
                            lng <= 92.7;

                        if (!isVerified || !isValidGps) continue;

                        if (_selectedUpazilaId != 'all' &&
                            (d['upazilaId'] ?? '').toString() !=
                                _selectedUpazilaId) {
                          continue;
                        }

                        filtered.add({'_docId': doc.id, ...d});
                      }

                      _latestFilteredOffices = filtered;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _syncMapToWebView();
                      });

                      return Column(
                        children: [
                          // Interactive Map (FlutterMap on Web, Leaflet.js WebView on Mobile)
                          SizedBox(
                            height: MediaQuery.of(context).size.height * 0.40,
                            child: Stack(
                              children: [
                                if (kIsWeb)
                                  FlutterMap(
                                    mapController: _flutterMapController,
                                    options: MapOptions(
                                      initialCenter: _webMapCenter,
                                      initialZoom: _webMapZoom,
                                      minZoom: 5.0,
                                      maxZoom: 18.0,
                                    ),
                                    children: [
                                      TileLayer(
                                        urlTemplate:
                                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                        userAgentPackageName:
                                            'com.krishikotha.app',
                                      ),
                                      MarkerLayer(
                                        markers: [
                                          if (_userLat != null &&
                                              _userLng != null)
                                            Marker(
                                              point: LatLng(
                                                  _userLat!, _userLng!),
                                              width: 22,
                                              height: 22,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xFF0288D1),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                    color: Colors.white,
                                                    width: 3,
                                                  ),
                                                  boxShadow: const [
                                                    BoxShadow(
                                                      color: Colors.black26,
                                                      blurRadius: 6,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ...filtered.map((o) {
                                            final lat =
                                                (o['latitude'] as num).toDouble();
                                            final lng =
                                                (o['longitude'] as num)
                                                    .toDouble();
                                            return Marker(
                                              point: LatLng(lat, lng),
                                              width: 38,
                                              height: 38,
                                              child: GestureDetector(
                                                onTap: () =>
                                                    _showOfficeDetailsSheet(o),
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    color:
                                                        const Color(0xFF1B5E20),
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: Colors.white,
                                                      width: 2.5,
                                                    ),
                                                    boxShadow: const [
                                                      BoxShadow(
                                                        color: Colors.black26,
                                                        blurRadius: 6,
                                                        offset: Offset(0, 2),
                                                      ),
                                                    ],
                                                  ),
                                                  child: const Icon(
                                                    Icons.account_balance_rounded,
                                                    color: Colors.white,
                                                    size: 18,
                                                  ),
                                                ),
                                              ),
                                            );
                                          }),
                                        ],
                                      ),
                                    ],
                                  )
                                else if (_webController != null)
                                  WebViewWidget(controller: _webController!),
                                // Floating Zoom In / Zoom Out / GPS Controls
                                Positioned(
                                  right: 12,
                                  bottom: 14,
                                  child: Column(
                                    children: [
                                      _mapFab(
                                        icon: Icons.add_rounded,
                                        onTap: () {
                                          if (kIsWeb) {
                                            final cam =
                                                _flutterMapController.camera;
                                            _flutterMapController.move(
                                              cam.center,
                                              (cam.zoom + 1).clamp(5.0, 18.0),
                                            );
                                          } else {
                                            _webController?.runJavaScript(
                                                'window.zoomInMap();');
                                          }
                                        },
                                      ),
                                      const SizedBox(height: 8),
                                      _mapFab(
                                        icon: Icons.remove_rounded,
                                        onTap: () {
                                          if (kIsWeb) {
                                            final cam =
                                                _flutterMapController.camera;
                                            _flutterMapController.move(
                                              cam.center,
                                              (cam.zoom - 1).clamp(5.0, 18.0),
                                            );
                                          } else {
                                            _webController?.runJavaScript(
                                                'window.zoomOutMap();');
                                          }
                                        },
                                      ),
                                      const SizedBox(height: 8),
                                      _mapFab(
                                        icon: Icons.my_location_rounded,
                                        color: const Color(0xFF0288D1),
                                        onTap: _locateUser,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Office List Header
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                            color: const Color(0xFFE8F5E9),
                            child: Text(
                              'যাচাইকৃত কৃষি অফিস (${filtered.length} টি)',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1B5E20),
                              ),
                            ),
                          ),

                          // Filtered Offices List or Empty State
                          Expanded(
                            child: snapshot.connectionState ==
                                        ConnectionState.waiting &&
                                    docs.isEmpty
                                ? const Center(
                                    child: CircularProgressIndicator(
                                        color: Color(0xFF2E7D32)),
                                  )
                                : filtered.isEmpty
                                    ? const Center(
                                        child: Padding(
                                          padding: EdgeInsets.all(24),
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.location_off_rounded,
                                                size: 46,
                                                color: Color(0xFF90A4AE),
                                              ),
                                              SizedBox(height: 10),
                                              Text(
                                                'এই জেলা/উপজেলায় এখনো কোনো যাচাইকৃত কৃষি অফিসের তথ্য যুক্ত করা হয়নি',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF455A64),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                    : ListView.builder(
                                        padding: const EdgeInsets.all(12),
                                        itemCount: filtered.length,
                                        itemBuilder: (ctx, i) =>
                                            _buildOfficeCard(filtered[i], i),
                                      ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _dropdownBox({
    required String? value,
    required String hint,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAF7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFC8E6C9)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          hint: Text(hint, style: const TextStyle(fontSize: 12)),
          style: const TextStyle(
              fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E281F)),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _mapFab({
    required IconData icon,
    required VoidCallback onTap,
    Color color = const Color(0xFF1B5E20),
  }) {
    return Material(
      color: Colors.white,
      elevation: 4,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, size: 20, color: color),
        ),
      ),
    );
  }

  Widget _buildOfficeCard(Map<String, dynamic> o, [int index = 0]) {
    final lat = (o['latitude'] as num).toDouble();
    final lng = (o['longitude'] as num).toDouble();
    final addr = (o['address'] ?? o['fullAddress'] ?? '').toString();
    final phone = (o['phone'] ?? o['phoneNumber'] ?? o['officerPhone'] ?? '').toString();
    final upa = (o['upazila'] ?? o['upazilaBnName'] ?? '').toString();
    final dist = (o['district'] ?? o['districtBnName'] ?? '').toString();
    final officerName = (o['officerName'] ?? '').toString();
    final officerDesignation = (o['officerDesignation'] ?? '').toString();
    final photoUrl = _getOfficerPhotoUrl(o);

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 260 + (index.clamp(0, 6) * 55)),
      curve: Curves.easeOutCubic,
      builder: (context, val, child) {
        return Opacity(
          opacity: val,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - val)),
            child: child,
          ),
        );
      },
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        elevation: 2,
        shadowColor: const Color(0xFF1B5E20).withOpacity(0.12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFDCE8DC)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (kIsWeb) {
              _flyToMap(lat, lng, 15.0);
            } else {
              _webController?.runJavaScript('window.flyToOffice($lat, $lng);');
            }
            _showOfficeDetailsSheet(o);
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipOval(
                      child: photoUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: photoUrl,
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => Container(
                                width: 48,
                                height: 48,
                                color: const Color(0xFFE8F5E9),
                                child: const Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF2E7D32),
                                    ),
                                  ),
                                ),
                              ),
                              errorWidget: (_, __, ___) => Container(
                                width: 48,
                                height: 48,
                                color: const Color(0xFFC8E6C9),
                                child: const Icon(Icons.person_rounded,
                                    color: Color(0xFF1B5E20)),
                              ),
                            )
                          : Container(
                              width: 48,
                              height: 48,
                              color: const Color(0xFFC8E6C9),
                              child: const Icon(Icons.person_rounded,
                                  color: Color(0xFF1B5E20), size: 26),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (o['officeName'] ?? '').toString(),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1B5E20),
                            ),
                          ),
                          if (officerName.isNotEmpty)
                            Text(
                              '$officerName${officerDesignation.isNotEmpty ? ' • $officerDesignation' : ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF455A64),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_userLat != null && _userLng != null)
                      _badge(
                        '${toBanglaDigits(_haversineKm(_userLat!, _userLng!, lat, lng).toStringAsFixed(1))} কিমি',
                        const Color(0xFFE1F5FE),
                        const Color(0xFF0288D1),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '$addr${upa.isNotEmpty ? ', $upa' : ''}${dist.isNotEmpty ? ', $dist' : ''}',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xFF546E7A)),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _callPhone(phone),
                        icon: const Icon(Icons.phone, size: 15),
                        label: Text(phone.isNotEmpty ? phone : 'নম্বর নেই',
                            overflow: TextOverflow.ellipsis),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1B5E20),
                          side: const BorderSide(color: Color(0xFFC8E6C9)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _openDirections(lat, lng),
                        icon: const Icon(Icons.directions, size: 15),
                        label: const Text('ডিরেকশন'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00897B),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                      ),
                    ),
                  ],
                ),
                _buildScheduleSection(o, compact: true),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _buildLeafletHtml() {
    return '''
<!DOCTYPE html>
<html lang="bn">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no" />
  <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
  <link rel="stylesheet" href="https://unpkg.com/leaflet.markercluster@1.5.3/dist/MarkerCluster.css" />
  <link rel="stylesheet" href="https://unpkg.com/leaflet.markercluster@1.5.3/dist/MarkerCluster.Default.css" />
  <style>
    html, body, #map { margin: 0; padding: 0; width: 100%; height: 100%; background: #E8F5E9; }
    .leaflet-control-attribution { display: none !important; }
    @keyframes officePinPulse {
      0% { box-shadow: 0 0 0 0 rgba(27, 94, 32, 0.55); }
      70% { box-shadow: 0 0 0 12px rgba(27, 94, 32, 0); }
      100% { box-shadow: 0 0 0 0 rgba(27, 94, 32, 0); }
    }
    .office-pin-pulse { animation: officePinPulse 2s infinite; }
  </style>
</head>
<body>
  <div id="map"></div>
  <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
  <script src="https://unpkg.com/leaflet.markercluster@1.5.3/dist/leaflet.markercluster.js"></script>
  <script>
    const map = L.map('map', { attributionControl: false, zoomControl: false }).setView([23.685, 90.3563], 7);
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      attribution: ''
    }).addTo(map);

    const clusterGroup = (typeof L.markerClusterGroup === 'function')
      ? L.markerClusterGroup({ showCoverageOnHover: false, maxClusterRadius: 45 }).addTo(map)
      : L.layerGroup().addTo(map);

    let userMarker = null;
    const greenIcon = L.divIcon({
      className: 'agri-green-pin',
      html: '<div class="office-pin-pulse" style="width:28px;height:28px;border-radius:50% 50% 50% 0;background:linear-gradient(135deg,#2E7D32,#1B5E20);border:2.5px solid #fff;transform:rotate(-45deg);display:flex;align-items:center;justify-content:center;"><div style="width:8px;height:8px;background:#A5D6A7;border-radius:50%;transform:rotate(45deg);"></div></div>',
      iconSize: [28, 28],
      iconAnchor: [14, 28]
    });

    window.updateOffices = function(list) {
      clusterGroup.clearLayers();
      const bounds = [];
      (list || []).forEach(o => {
        const lat = Number(o.latitude);
        const lng = Number(o.longitude);
        if (!isNaN(lat) && !isNaN(lng)) {
          bounds.push([lat, lng]);
          const m = L.marker([lat, lng], { icon: greenIcon });
          m.bindPopup('<b>' + (o.officeName || '') + '</b><br/>' + (o.upazila || '') + ', ' + (o.district || ''));
          m.on('click', () => {
            if (window.AgriOfficeBridge) {
              window.AgriOfficeBridge.postMessage(JSON.stringify({ type: 'officeClick', id: o.id }));
            }
          });
          clusterGroup.addLayer(m);
        }
      });
      if (bounds.length > 0) {
        map.fitBounds(bounds, { padding: [32, 32], maxZoom: 14 });
      }
    };

    window.setUserLocation = function(lat, lng) {
      if (userMarker) map.removeLayer(userMarker);
      userMarker = L.circleMarker([lat, lng], {
        radius: 8, fillColor: '#0288D1', color: '#fff', weight: 3, opacity: 1, fillOpacity: 0.95
      }).addTo(map).bindPopup('<b>আপনার বর্তমান অবস্থান</b>');
      map.flyTo([lat, lng], 12);
    };

    window.zoomInMap = function() { map.zoomIn(); };
    window.zoomOutMap = function() { map.zoomOut(); };
    window.flyToOffice = function(lat, lng) { map.flyTo([lat, lng], 15); };
    window.flyToArea = function(lat, lng, zoom) { map.flyTo([lat, lng], zoom || 12); };
  </script>
</body>
</html>
''';
  }
}
