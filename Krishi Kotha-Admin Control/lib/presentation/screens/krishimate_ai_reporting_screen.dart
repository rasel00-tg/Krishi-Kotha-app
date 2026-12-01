import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/constants/admin_colors.dart';
import '../../core/responsive/responsive_layout.dart';
import '../widgets/admin_stat_card.dart';
import '../widgets/admin_loading_indicator.dart';

class KrishiMateAiReportingScreen extends StatefulWidget {
  const KrishiMateAiReportingScreen({super.key});

  @override
  State<KrishiMateAiReportingScreen> createState() => _KrishiMateAiReportingScreenState();
}

class _KrishiMateAiReportingScreenState extends State<KrishiMateAiReportingScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  late final Stream<QuerySnapshot> _prescriptionsStream;
  final Map<String, Map<String, dynamic>> _userInfoCache = {};
  final Set<String> _fetchingUids = {};

  @override
  void initState() {
    super.initState();
    // Missing Composite Index এড়াতে orderBy ছাড়াই নিরাপদ collectionGroup('krishimate_history').limit(50)
    _prescriptionsStream = FirebaseFirestore.instance
        .collectionGroup('krishimate_history')
        .limit(50)
        .snapshots();
  }

  void _ensureUserCached(String uid) {
    if (uid.isEmpty || _userInfoCache.containsKey(uid) || _fetchingUids.contains(uid)) return;
    _fetchingUids.add(uid);
    FirebaseFirestore.instance.collection('users').doc(uid).get().then((doc) {
      if (doc.exists && doc.data() != null) {
        _userInfoCache[uid] = doc.data()!;
      } else {
        _userInfoCache[uid] = {};
      }
      _fetchingUids.remove(uid);
      if (mounted) setState(() {});
    }).catchError((_) {
      _userInfoCache[uid] = {};
      _fetchingUids.remove(uid);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _toBanglaNumber(int number) {
    const banglaDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    final s = number.toString();
    final buffer = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final ch = s[i];
      final digit = int.tryParse(ch);
      if (digit != null) {
        buffer.write(banglaDigits[digit]);
      } else {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  String _formatDateTime(dynamic timestamp) {
    if (timestamp == null) return 'অজ্ঞাত সময়';
    DateTime dt;
    if (timestamp is Timestamp) {
      dt = timestamp.toDate();
    } else if (timestamp is String) {
      dt = DateTime.tryParse(timestamp) ?? DateTime.now();
    } else {
      return 'অজ্ঞাত সময়';
    }

    final datePart = DateFormat('dd MMM yyyy, hh:mm a').format(dt);
    return datePart;
  }

  bool _isCreatedToday(dynamic timestamp) {
    if (timestamp == null) return false;
    DateTime dt;
    if (timestamp is Timestamp) {
      dt = timestamp.toDate();
    } else if (timestamp is String) {
      final parsed = DateTime.tryParse(timestamp);
      if (parsed == null) return false;
      dt = parsed;
    } else {
      return false;
    }

    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day, 0, 0, 0);
    return dt.isAfter(startOfToday);
  }

  String _resolveImage(Map<String, dynamic> data) {
    final raw = (data['imageUrl'] ??
            data['image_url'] ??
            data['image'] ??
            data['photoUrl'] ??
            data['attachmentUrl'] ??
            data['user_image_thumb'] ??
            '')
        .toString()
        .trim();
    if (raw.startsWith('http') || raw.startsWith('data:image')) return raw;
    return '';
  }

  String _resolveAnswer(Map<String, dynamic> data) {
    final direct = (data['answer'] ??
            data['response'] ??
            data['aiResponse'] ??
            data['reply'] ??
            data['solution'] ??
            '')
        .toString()
        .trim();
    if (direct.isNotEmpty) return direct;
    final causes = data['causes_and_symptoms'];
    if (causes is List && causes.isNotEmpty) {
      return causes.map((e) => e.toString()).join('\n');
    }
    return (data['disease_name'] ?? data['title'] ?? '').toString().trim();
  }

  String _resolveUserFeedback(Map<String, dynamic> data, String answerText) {
    final fbText = (data['userFeedback'] ??
            data['feedbackText'] ??
            data['feedbackComment'] ??
            (data['feedback'] != null && data['feedback'].toString().trim() != answerText
                ? data['feedback']
                : '') ??
            '')
        .toString()
        .trim();
    final String likedStr = (data['isHelpful'] == true || data['liked'] == true)
        ? 'ভালো লেগেছে 👍'
        : ((data['isHelpful'] == false || data['liked'] == false) ? 'অসন্তুষ্ট 👎' : '');
    final String ratingStr = data['rating'] != null ? 'রেটিং: ${data['rating']}' : '';
    return [likedStr, ratingStr, fbText].where((e) => e.isNotEmpty).join(' • ');
  }

  Widget _buildResolvedImageWidget(
    String imgStr, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
  }) {
    if (imgStr.startsWith('data:image')) {
      try {
        final parts = imgStr.split(',');
        final Uint8List bytes = base64Decode(parts.length > 1 ? parts[1] : parts[0]);
        return Image.memory(
          bytes,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        );
      } catch (_) {
        return const SizedBox.shrink();
      }
    }
    return Image.network(
      imgStr,
      width: width,
      height: height,
      fit: fit,
      loadingBuilder: (ctx, child, progress) {
        if (progress == null) return child;
        return Container(
          width: width,
          height: height,
          color: const Color(0xFFF1F5F9),
          alignment: Alignment.center,
          child: const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2, color: AdminColors.primary),
          ),
        );
      },
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  }

  void _showFullImagePreview(BuildContext context, String imgStr) {
    if (imgStr.isEmpty) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 600),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'আপলোডকৃত ছবির পূর্ণ প্রিভিউ',
                      style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: _buildResolvedImageWidget(imgStr, fit: BoxFit.contain),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openDetailDialog(BuildContext context, Map<String, dynamic> data) {
    final plantName = data['plant_name']?.toString() ?? data['category']?.toString() ?? 'সাধারণ কৃষি';
    final diseaseName = data['disease_name']?.toString() ?? data['title']?.toString() ?? 'KrishiMate AI পরামর্শ';
    final userQuery = data['question']?.toString() ?? data['user_query']?.toString() ?? data['user_symptoms']?.toString() ?? 'কোনো লক্ষণ উল্লেখ নেই';
    final imageUrl = _resolveImage(data);
    final answerText = _resolveAnswer(data);
    final userFeedback = _resolveUserFeedback(data, answerText);
    final confidence = data['confidence']?.toString() ?? '${data['confidence_percentage'] ?? 0}%';
    final isDeletedByUser = data['isDeletedByUser'] == true;
    final userPhone = data['userPhone']?.toString() ?? data['user_phone']?.toString() ?? 'গেস্ট ইউজার';
    final userName = data['userName']?.toString() ?? data['user_name']?.toString();
    final userDistrict = data['userDistrict']?.toString() ?? data['user_district']?.toString() ?? '';
    final timeStr = _formatDateTime(data['createdAt'] ?? data['created_at']);

    List<String> getList(String key) {
      final raw = data[key];
      if (raw is List) {
        return raw.map((e) => e.toString()).toList();
      }
      return [];
    }

    final causes = getList('causes_and_symptoms');
    final organic = getList('organic_cures');
    final precautions = getList('precaution_and_care');
    final chemicalRaw = data['chemical_cures'];

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          width: 720,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AdminColors.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.smart_toy_rounded, color: AdminColors.primary, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'KrishiMate AI প্রেসক্রিপশন বিস্তারিত',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                          ),
                          Text(
                            timeStr,
                            style: const TextStyle(fontSize: 12, color: AdminColors.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: AdminColors.textMuted),
                  ),
                ],
              ),
              const Divider(height: 24),

              // Scrollable Body
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // User & Status Banner
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDeletedByUser ? const Color(0xFFFFEBEE) : const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDeletedByUser ? const Color(0xFFFFCDD2) : const Color(0xFFC8E6C9),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isDeletedByUser ? Icons.delete_outline_rounded : Icons.check_circle_rounded,
                              color: isDeletedByUser ? const Color(0xFFD32F2F) : const Color(0xFF2E7D32),
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'ব্যবহারকারী: ${userName?.isNotEmpty == true ? "$userName ($userPhone)" : userPhone}',
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isDeletedByUser
                                        ? 'স্ট্যাটাস: ব্যবহারকারী কর্তৃক ডিলিটকৃত (ইউজার অ্যাপে লুকানো, সেন্ট্রাল ক্লাউড ব্যাকআপ সক্রিয়)'
                                        : 'স্ট্যাটাস: সক্রিয় (ব্যবহারকারীর হিস্ট্রিতে দৃশ্যমান)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isDeletedByUser ? const Color(0xFFC62828) : const Color(0xFF1B5E20),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Crop & Disease Summary Card
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F8E9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFA5D6A7)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF2E7D32),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          plantName,
                                          style: const TextStyle(fontSize: 13, color: Colors.white, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: const Color(0xFF2E7D32)),
                                        ),
                                        child: Text(
                                          'নির্ভুলতা: $confidence',
                                          style: const TextStyle(fontSize: 12, color: Color(0xFF2E7D32), fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    diseaseName,
                                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF1B5E20)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // User Query / Symptoms
                      const Text(
                        'কৃষকের জিজ্ঞাসা / লক্ষণসমূহ:',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8F9FA),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AdminColors.border),
                        ),
                        child: Text(
                          userQuery,
                          style: const TextStyle(fontSize: 13.5, color: Color(0xFF37474F), height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // AI Answer / Response
                      if (answerText.isNotEmpty) ...[
                        const Text(
                          'KrishiMate AI-এর উত্তর / পরামর্শ:',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1B5E20)),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F8E9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFC8E6C9)),
                          ),
                          child: Text(
                            answerText,
                            style: const TextStyle(fontSize: 13.5, color: Color(0xFF1E293B), height: 1.45),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // User Feedback / Rating
                      if (userFeedback.isNotEmpty) ...[
                        const Text(
                          'ব্যবহারকারীর ফিডব্যাক:',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8)),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Text(
                            userFeedback,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xFF1E3A8A)),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Cloudflare R2 / Base64 Uploaded Plant Image (Click to Preview Full)
                      if (imageUrl.isNotEmpty) ...[
                        const Text(
                          'সংযুক্ত উদ্ভিদের ছবি (ক্লিক করে বড় করুন):',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                        ),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => _showFullImagePreview(context, imageUrl),
                          borderRadius: BorderRadius.circular(12),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border.all(color: AdminColors.border),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: _buildResolvedImageWidget(
                                imageUrl,
                                height: 240,
                                width: double.infinity,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Causes and Symptoms
                      if (causes.isNotEmpty) ...[
                        const Text(
                          'রোগের কারণ ও লক্ষণসমূহ:',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                        ),
                        const SizedBox(height: 6),
                        ...causes.map((c) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('• ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AdminColors.primary)),
                                  Expanded(child: Text(c, style: const TextStyle(fontSize: 13, height: 1.4))),
                                ],
                              ),
                            )),
                        const SizedBox(height: 14),
                      ],

                      // Organic Cures
                      if (organic.isNotEmpty) ...[
                        const Text(
                          'জৈব ও প্রাকৃতিক প্রতিকার:',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF2E7D32)),
                        ),
                        const SizedBox(height: 6),
                        ...organic.map((o) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.eco_rounded, size: 16, color: Color(0xFF2E7D32)),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text(o, style: const TextStyle(fontSize: 13, height: 1.4))),
                                ],
                              ),
                            )),
                        const SizedBox(height: 14),
                      ],

                      // Chemical Cures
                      if (chemicalRaw is List && chemicalRaw.isNotEmpty) ...[
                        const Text(
                          'রাসায়নিক সমাধান ও সঠিক মাত্রা:',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFFC62828)),
                        ),
                        const SizedBox(height: 6),
                        ...chemicalRaw.map((chem) {
                          if (chem is Map) {
                            final name = chem['name']?.toString() ?? '';
                            final dosage = chem['dosage']?.toString() ?? '';
                            final instruction = chem['instruction']?.toString() ?? '';
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF3E0),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFFFCC80)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFE65100))),
                                  if (dosage.isNotEmpty) Text('মাত্রা: $dosage', style: const TextStyle(fontSize: 12.5, color: Color(0xFF5D4037))),
                                  if (instruction.isNotEmpty) Text('প্রয়োগ: $instruction', style: const TextStyle(fontSize: 12, color: Color(0xFF757575))),
                                ],
                              ),
                            );
                          }
                          return Text('• ${chem.toString()}');
                        }),
                        const SizedBox(height: 14),
                      ],

                      // Precaution & Care
                      if (precautions.isNotEmpty) ...[
                        const Text(
                          'সতর্কতা ও ভবিষ্যত যত্ন:',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                        ),
                        const SizedBox(height: 6),
                        ...precautions.map((p) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.shield_outlined, size: 16, color: AdminColors.primary),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text(p, style: const TextStyle(fontSize: 13, height: 1.4))),
                                ],
                              ),
                            )),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AdminColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  ),
                  child: const Text('বন্ধ করুন', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);

    return StreamBuilder<QuerySnapshot>(
      stream: _prescriptionsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          // Fallback stream
          return StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collectionGroup('krishimate_history').limit(50).snapshots(),
            builder: (ctx, fallbackSnap) {
              if (fallbackSnap.connectionState == ConnectionState.waiting && !fallbackSnap.hasData) {
                return const AdminLoadingIndicator(message: 'তথ্য লোডিং হচ্ছে.....');
              }
              return _buildContent(fallbackSnap.data?.docs ?? [], isMobile);
            },
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
          return const AdminLoadingIndicator(message: 'তথ্য লোডিং হচ্ছে.....');
        }

        final docs = snapshot.data?.docs ?? [];
        return _buildContent(docs, isMobile);
      },
    );
  }

  Widget _buildContent(List<QueryDocumentSnapshot> rawDocs, bool isMobile) {
    // 1. Process documents into Maps + resolve uid from doc.reference.parent.parent.id + user cache
    int extractMs(Map<String, dynamic> m) {
      final ts = m['createdAt'] ?? m['timestamp'] ?? m['created_at'] ?? m['createdAtMs'];
      if (ts is Timestamp) return ts.millisecondsSinceEpoch;
      if (ts is int) return ts;
      if (ts is num) return ts.toInt();
      if (ts is String) return DateTime.tryParse(ts)?.millisecondsSinceEpoch ?? 0;
      return 0;
    }

    final allList = rawDocs.map((doc) {
      final map = Map<String, dynamic>.from(doc.data() as Map<String, dynamic>);
      map['doc_id'] = doc.id;
      final uid = doc.reference.parent.parent?.id ?? (map['userId'] ?? map['user_id'] ?? '').toString();
      map['resolved_uid'] = uid;

      final cachedUser = uid.isNotEmpty ? _userInfoCache[uid] : null;
      final uName = (map['userName'] ?? map['user_name'] ?? cachedUser?['name'] ?? '').toString().trim();
      final uEmail = (map['userEmail'] ?? map['user_email'] ?? cachedUser?['email'] ?? '').toString().trim();
      final uPhone = (map['userPhone'] ?? map['user_phone'] ?? cachedUser?['phone'] ?? '').toString().trim();
      final uDist = (map['userDistrict'] ?? map['user_district'] ?? cachedUser?['district'] ?? '').toString().trim();
      final uAvatar = (map['userAvatar'] ?? map['image_url'] ?? cachedUser?['image_url'] ?? cachedUser?['photo_url'] ?? cachedUser?['photoUrl'] ?? '').toString().trim();

      if (uid.isNotEmpty && cachedUser == null && (uName.isEmpty || uDist.isEmpty || (uEmail.isEmpty && uPhone.isEmpty))) {
        _ensureUserCached(uid);
      }

      map['resolved_name'] = uName.isNotEmpty ? uName : 'কৃষক ভাই';
      map['resolved_email'] = uEmail;
      map['resolved_phone'] = uPhone.isNotEmpty ? uPhone : 'গেস্ট ইউজার';
      map['resolved_district'] = uDist;
      map['resolved_avatar'] = uAvatar;
      return map;
    }).toList()
      ..sort((a, b) => extractMs(b).compareTo(extractMs(a)));

    // 2. Calculate Today's Successful Questions Metric
    final todaySuccessList = allList.where((item) {
      final isNonAgri = item['is_non_agri'] == true || item['isNonAgri'] == true;
      final isNotPlant = item['is_not_plant_image'] == true || item['isNotPlantImage'] == true;
      if (isNonAgri || isNotPlant) return false;
      return _isCreatedToday(item['createdAt'] ?? item['timestamp'] ?? item['created_at']);
    }).toList();

    final todaySuccessCount = todaySuccessList.length;
    final totalConsultations = allList.length;
    final deletedCount = allList.where((item) => item['isDeletedByUser'] == true).length;
    final activeCount = totalConsultations - deletedCount;

    // 3. Search Filtering (Mobile, Email, Name, District, Question, Crop)
    final filteredList = allList.where((item) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase().trim();
      final phone = (item['resolved_phone'] ?? '').toString().toLowerCase();
      final email = (item['resolved_email'] ?? '').toString().toLowerCase();
      final name = (item['resolved_name'] ?? '').toString().toLowerCase();
      final dist = (item['resolved_district'] ?? '').toString().toLowerCase();
      final crop = (item['plant_name'] ?? item['category'] ?? '').toString().toLowerCase();
      final question = (item['question'] ?? item['user_query'] ?? '').toString().toLowerCase();
      return phone.contains(q) || email.contains(q) || name.contains(q) || dist.contains(q) || crop.contains(q) || question.contains(q);
    }).toList();

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Banner
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1B5E20), Color(0xFF2E7D32)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'KrishiMate AI রোগ শনাক্তকরণ ড্যাশবোর্ড',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'কৃষকদের আপলোডকৃত উদ্ভিদের রোগ নির্ণয়, ক্লাউড প্রেসক্রিপশন ও হিস্ট্রি ব্যবহারের রিয়েল-টাইম তদারকি ও রিপোর্টিং।',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.9),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isMobile)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.smart_toy_rounded, color: Colors.white, size: 36),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Top Metric Cards Grid
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 900;
              final crossAxisCount = isWide ? 4 : (constraints.maxWidth > 600 ? 2 : 1);

              return GridView.count(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: isWide ? 1.6 : 2.0,
                children: [
                  // ৩. আজকের সফল প্রশ্ন মেট্রিক কার্ড (Today's Total Success Metric)
                  AdminStatCard(
                    title: 'আজকের সফল প্রশ্ন',
                    value: '${_toBanglaNumber(todaySuccessCount)} টি',
                    icon: Icons.task_alt_rounded,
                    iconBgColor: const Color(0xFFE8F5E9),
                    iconColor: const Color(0xFF2E7D32),
                    subtitle: 'আজ রাত ১২:০০ টা থেকে এআই সফল সমাধান',
                    subtitleColor: const Color(0xFF2E7D32),
                  ),
                  AdminStatCard(
                    title: 'মোট প্রেসক্রিপশন',
                    value: '${_toBanglaNumber(totalConsultations)} টি',
                    icon: Icons.psychology_rounded,
                    iconBgColor: AdminColors.primaryContainer,
                    iconColor: AdminColors.primary,
                    subtitle: 'সর্বমোট এগ্রো প্যাথোলজি কিউরি',
                  ),
                  AdminStatCard(
                    title: 'সক্রিয় প্রেসক্রিপশন',
                    value: '${_toBanglaNumber(activeCount)} টি',
                    icon: Icons.eco_rounded,
                    iconBgColor: const Color(0xFFE0F2F1),
                    iconColor: const Color(0xFF00796B),
                    subtitle: 'ব্যবহারকারীদের সংরক্ষিত হিস্ট্রিতে বিদ্যমান',
                  ),
                  AdminStatCard(
                    title: 'ডিলিটকৃত হিস্ট্রি',
                    value: '${_toBanglaNumber(deletedCount)} টি',
                    icon: Icons.delete_outline_rounded,
                    iconBgColor: const Color(0xFFFFEBEE),
                    iconColor: const Color(0xFFC62828),
                    subtitle: 'ব্যবহারকারী অ্যাপ থেকে মুছে ফেলেছেন',
                    subtitleColor: const Color(0xFFC62828),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 28),

          // ৫. স্মার্ট ইউজার ফিল্টারিং ও সার্চ বার (Smart User Filtering & Search Bar)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AdminColors.border),
              boxShadow: const [
                BoxShadow(color: AdminColors.cardShadow, blurRadius: 10, offset: Offset(0, 4)),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) {
                      setState(() => _searchQuery = val);
                    },
                    decoration: InputDecoration(
                      hintText: 'ব্যবহারকারীর মোবাইল নম্বর বা ইমেইল দিয়ে খুঁজুন...',
                      hintStyle: const TextStyle(fontSize: 13.5, color: AdminColors.textMuted),
                      prefixIcon: const Icon(Icons.search_rounded, color: AdminColors.primary),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AdminColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AdminColors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AdminColors.primary, width: 1.5),
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF9FBF9),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: () {
                    _searchController.clear();
                    setState(() => _searchQuery = '');
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('রিসেট', style: TextStyle(fontWeight: FontWeight.w700)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AdminColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // ৪. সম্পূর্ণ প্রশ্নোত্তর তালিকা ও ডেটা-টেবিল (Full Questions & Answers List)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AdminColors.border),
              boxShadow: const [
                BoxShadow(color: AdminColors.cardShadow, blurRadius: 10, offset: Offset(0, 4)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'KrishiMate AI হিস্ট্রি ও প্রেসক্রিপশন লগ',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AdminColors.primaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'মোট: ${_toBanglaNumber(filteredList.length)} টি',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AdminColors.primary),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                if (filteredList.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        const Icon(Icons.search_off_rounded, size: 48, color: AdminColors.textMuted),
                        const SizedBox(height: 10),
                        Text(
                          _searchQuery.isNotEmpty ? 'এই নম্বরে কোনো হিস্ট্রি পাওয়া যায়নি' : 'এখনও কোনো প্রেসক্রিপশন হিস্ট্রি রেকর্ড নেই',
                          style: const TextStyle(fontSize: 14, color: AdminColors.textMuted, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.all(const Color(0xFFF1F8E9)),
                      dataRowMinHeight: 56,
                      dataRowMaxHeight: 64,
                      columnSpacing: 24,
                      columns: const [
                        DataColumn(label: Text('তারিখ ও সময়', style: TextStyle(fontWeight: FontWeight.w700))),
                        DataColumn(label: Text('ব্যবহারকারীর তথ্য', style: TextStyle(fontWeight: FontWeight.w700))),
                        DataColumn(label: Text('ফসলের নাম', style: TextStyle(fontWeight: FontWeight.w700))),
                        DataColumn(label: Text('শনাক্তকৃত রোগ', style: TextStyle(fontWeight: FontWeight.w700))),
                        DataColumn(label: Text('স্ট্যাটাস ব্যাজ', style: TextStyle(fontWeight: FontWeight.w700))),
                        DataColumn(label: Text('অ্যাকশন', style: TextStyle(fontWeight: FontWeight.w700))),
                      ],
                      rows: filteredList.map((item) {
                        final isDeleted = item['isDeletedByUser'] == true;
                        final plant = item['plant_name']?.toString() ?? item['category']?.toString() ?? 'সাধারণ কৃষি';
                        final question = (item['question'] ?? item['user_query'] ?? item['user_symptoms'] ?? '').toString().trim();
                        final answerText = _resolveAnswer(item);
                        final userFeedback = _resolveUserFeedback(item, answerText);
                        final imgUrl = _resolveImage(item);
                        final uName = item['resolved_name']?.toString() ?? 'কৃষক ভাই';
                        final phone = item['resolved_phone']?.toString() ?? 'গেস্ট ইউজার';
                        final email = item['resolved_email']?.toString() ?? '';
                        final dist = item['resolved_district']?.toString() ?? '';
                        final time = _formatDateTime(item['createdAt'] ?? item['timestamp'] ?? item['created_at']);

                        return DataRow(
                          cells: [
                            DataCell(Text(time, style: const TextStyle(fontSize: 12.5, color: AdminColors.textPrimary))),
                            DataCell(
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    uName,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AdminColors.textPrimary),
                                  ),
                                  Text(
                                    '${email.isNotEmpty ? email : phone}${dist.isNotEmpty ? ' • $dist' : ''}',
                                    style: const TextStyle(fontSize: 11, color: AdminColors.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            DataCell(
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8F5E9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFA5D6A7)),
                                ),
                                child: Text(
                                  plant,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1B5E20)),
                                ),
                              ),
                            ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 260),
                                child: Row(
                                  children: [
                                    if (imgUrl.isNotEmpty) ...[
                                      InkWell(
                                        onTap: () => _showFullImagePreview(context, imgUrl),
                                        borderRadius: BorderRadius.circular(8),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(8),
                                          child: _buildResolvedImageWidget(imgUrl, width: 40, height: 40, fit: BoxFit.cover),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          if (question.isNotEmpty)
                                            Text(
                                              'প্রশ্ন: $question',
                                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          Text(
                                            'উত্তর: $answerText',
                                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF1B5E20)),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          if (userFeedback.isNotEmpty)
                                            Text(
                                              'ফিডব্যাক: $userFeedback',
                                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8)),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            DataCell(
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isDeleted ? const Color(0xFFFFEBEE) : const Color(0xFFE8F5E9),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: isDeleted ? const Color(0xFFFFCDD2) : const Color(0xFFA5D6A7),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isDeleted ? const Color(0xFFD32F2F) : const Color(0xFF2E7D32),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      isDeleted ? 'ইউজার ডিলিট করেছে' : 'সক্রিয়',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: isDeleted ? const Color(0xFFC62828) : const Color(0xFF1B5E20),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            DataCell(
                              ElevatedButton(
                                onPressed: () => _openDetailDialog(context, item),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF2E7D32),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.visibility_outlined, size: 14),
                                    SizedBox(width: 4),
                                    Text('বিস্তারিত দেখুন', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

