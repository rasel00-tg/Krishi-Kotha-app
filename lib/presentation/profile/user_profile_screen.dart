import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/utils/bangla_number_converter.dart';
import '../../core/widgets/custom_app_bar.dart';
import '../../core/widgets/custom_button.dart';
import '../../data/services/firebase_service.dart';
import '../../providers/auth_provider.dart';
import '../auth/profile_setup_screen.dart';
import '../navigation/main_navigation_screen.dart';

/// Firestore `users/{uid}` ডকুমেন্ট থেকে আসল প্রোফাইল ছবির URL নিরাপদে বের করে।
/// খালি স্ট্রিং (`""`), `'null'`, অতিরিক্ত স্পেস, `data:image/...` এবং রিলেটিভ R2 পাথ সঠিকভাবে হ্যান্ডেল করে।
String resolveProfilePhotoUrl(Map<String, dynamic>? data) {
  if (data == null) return '';
  const keys = [
    'photo_url',
    'photoUrl',
    'image_url',
    'imageUrl',
    'profileImage',
    'avatar',
    'image',
  ];
  for (final k in keys) {
    final val = data[k]?.toString().trim() ?? '';
    if (val.isEmpty || val.toLowerCase() == 'null') continue;
    if (val.startsWith('data:image/')) return val;
    if (val.startsWith('http://') || val.startsWith('https://')) return val;
    const r2Base = 'https://pub-660f3103c4924ba0a9526f4bbc8dd392.r2.dev/';
    return '$r2Base${val.replaceFirst(RegExp(r'^/+'), '')}';
  }
  return '';
}

/// R2 HTTPS URL এবং Base64 Data URL উভয়ই নিরাপদে ও দ্রুত রেন্ডার করে।
Widget buildResolvedProfileImage({
  required String photoUrl,
  required double size,
  required Widget fallback,
  int memCacheSize = 240,
}) {
  final clean = photoUrl.trim();
  if (clean.isEmpty) return fallback;

  if (clean.startsWith('data:image/')) {
    try {
      final commaIdx = clean.indexOf(',');
      if (commaIdx != -1) {
        final Uint8List bytes = base64Decode(clean.substring(commaIdx + 1));
        return Image.memory(
          bytes,
          key: ValueKey(clean.hashCode),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, err, __) {
            debugPrint('[ProfilePhoto] Base64 decode/render error: $err');
            return fallback;
          },
        );
      }
    } catch (e) {
      debugPrint('[ProfilePhoto] Invalid base64 data URI: $e');
      return fallback;
    }
  }

  return Image.network(
    clean,
    key: ValueKey(clean),
    width: size,
    height: size,
    fit: BoxFit.cover,
    cacheWidth: memCacheSize,
    cacheHeight: memCacheSize,
    webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
    loadingBuilder: (context, child, loadingProgress) {
      if (loadingProgress == null) return child;
      return Container(
        width: size,
        height: size,
        color: const Color(0xFFE8F5E9),
        child: const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.primary,
            ),
          ),
        ),
      );
    },
    errorBuilder: (context, err, stackTrace) {
      debugPrint('[ProfilePhoto] Image.network load failed ($clean): $err');
      return fallback;
    },
  );
}

class UserProfileScreen extends StatelessWidget {
  const UserProfileScreen({super.key});

  // Read Optimization: Cache user profile stream per activeUid
  static final Map<String, Stream<DocumentSnapshot<Map<String, dynamic>>>> _cachedStreams = {};

  static Stream<DocumentSnapshot<Map<String, dynamic>>> _getUserProfileStream(String uid) {
    return _cachedStreams.putIfAbsent(
      uid,
      () => FirebaseFirestore.instance.collection('users').doc(uid).snapshots().asBroadcastStream(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final user = auth.user;
    final activeUid = FirebaseAuth.instance.currentUser?.uid ?? user?.uid;

    Widget buildProfileBody(Map<String, dynamic>? data) {
      final name = data?['name'] as String? ?? user?.name ?? 'কৃষক ভাই';
      final phone = data?['phone'] as String? ?? user?.phone ?? '';
      final district = data?['district'] as String? ?? user?.district ?? '';
      final upazila = data?['upazila'] as String? ?? user?.upazila ?? '';
      final village = data?['village'] as String? ?? data?['village_name'] as String? ?? user?.village ?? '';
      final occupation = data?['occupation'] as String? ?? user?.occupation ?? 'কৃষক';
      final preferredCrops = List<String>.from(data?['preferred_crops'] ?? data?['preferredCrops'] ?? user?.preferredCrops ?? []);
      final rawPhoto = resolveProfilePhotoUrl(data);

      final locParts = [
        if (village.trim().isNotEmpty) village.trim(),
        if (upazila.trim().isNotEmpty) upazila.trim(),
        if (district.trim().isNotEmpty) district.trim(),
      ];
      final areaStr = locParts.isNotEmpty ? locParts.join(', ') : 'তথ্য প্রদান করা হয়নি';
      final cropsStr = preferredCrops.isNotEmpty ? preferredCrops.join(', ') : 'তথ্য প্রদান করা হয়নি';

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Farmer Avatar & Name Card
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: AppColors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 38,
                      backgroundColor: AppColors.primaryContainer,
                      child: rawPhoto.isNotEmpty
                          ? ClipOval(
                              child: buildResolvedProfileImage(
                                photoUrl: rawPhoto,
                                size: 76,
                                memCacheSize: 192,
                                fallback: Text(
                                  name.isNotEmpty ? name.substring(0, 1) : 'ক',
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ),
                            )
                          : Text(
                              name.isNotEmpty ? name.substring(0, 1) : 'ক',
                              style: const TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryDark,
                              ),
                            ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      phone.isNotEmpty
                          ? BanglaNumberConverter.toBangla(phone)
                          : 'অতিথি ব্যবহারকারী',
                      style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
                        );
                      },
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('তথ্য সংশোধন করুন'),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.primary),
                        minimumSize: const Size(160, 40),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Farming Details Card
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: AppColors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'কৃষি তথ্য ও এলাকা',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                    const Divider(color: AppColors.divider, height: 20),
                    _buildInfoTile(
                      icon: Icons.badge_outlined,
                      label: 'পেশা',
                      value: occupation,
                    ),
                    const SizedBox(height: 12),
                    _buildInfoTile(
                      icon: Icons.location_on_outlined,
                      label: 'এলাকা',
                      value: areaStr,
                    ),
                    const SizedBox(height: 12),
                    _buildInfoTile(
                      icon: Icons.eco_outlined,
                      label: 'প্রধান চাষকৃত ফসল',
                      value: cropsStr,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // App Information
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: const BorderSide(color: AppColors.border),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    _buildInfoTile(
                      icon: Icons.info_outline,
                      label: 'অ্যাপ সংস্করণ',
                      value: AppStrings.appVersion,
                    ),
                    const Divider(color: AppColors.divider, height: 20),
                    _buildInfoTile(
                      icon: Icons.support_agent_outlined,
                      label: 'সহায়তা হেল্পলাইন',
                      value: '১৬১২৩ (কৃষি কল সেন্টার)',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Logout Button
            CustomButton(
              text: 'লগআউট করুন',
              onPressed: () async {
                await auth.signOut();
                if (context.mounted) {
                  Navigator.pushAndRemoveUntil(
                    context,
                    MaterialPageRoute(builder: (_) => const MainNavigationScreen(initialIndex: 4)),
                    (route) => false,
                  );
                }
              },
              backgroundColor: AppColors.alertCritical,
              icon: Icons.logout_rounded,
            ),
            const SizedBox(height: 24),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const CustomAppBar(title: 'কৃষক প্রোফাইল'),
      body: (FirebaseService.isFirebaseInitialized &&
              activeUid != null &&
              activeUid.isNotEmpty &&
              !activeUid.startsWith('guest_'))
          ? StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _getUserProfileStream(activeUid),
              builder: (context, snapshot) {
                final data = snapshot.data?.data();
                return buildProfileBody(data);
              },
            )
          : buildProfileBody(null),
    );
  }

  Widget _buildInfoTile({required IconData icon, required String label, required String value}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.primary, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
