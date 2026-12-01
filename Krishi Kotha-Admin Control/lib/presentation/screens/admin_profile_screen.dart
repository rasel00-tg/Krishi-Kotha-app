import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/constants/admin_colors.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../core/utils/image_compressor/image_compressor.dart';
import '../../core/utils/platform_file_picker/platform_file_picker.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_firestore_service.dart';
import '../../data/services/r2_storage_service.dart';

class AdminProfileScreen extends StatefulWidget {
  final VoidCallback? onProfileUpdated;

  const AdminProfileScreen({super.key, this.onProfileUpdated});

  @override
  State<AdminProfileScreen> createState() => _AdminProfileScreenState();
}

class _AdminProfileScreenState extends State<AdminProfileScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  Map<String, dynamic>? _motherDoc;
  bool _motherLoaded = false;
  bool _initializedName = false;
  Uint8List? _pendingPhotoBytes;
  String? _pendingPhotoName;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadMotherDoc();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMotherDoc() async {
    try {
      final snap = await FirebaseFirestore.instance.collection('mother_admin').limit(1).get();
      if (!mounted) return;
      setState(() {
        _motherDoc = snap.docs.isNotEmpty ? snap.docs.first.data() : null;
        _motherLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _motherLoaded = true);
    }
  }

  DateTime? _parseTs(dynamic val) {
    if (val == null) return null;
    if (val is Timestamp) return val.toDate();
    if (val is DateTime) return val;
    if (val is String) return DateTime.tryParse(val);
    return null;
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final dd = dt.day.toString().padLeft(2, '0');
    return '$dd ${months[dt.month - 1]} ${dt.year}';
  }

  Future<void> _pickPhotoLocally() async {
    final picked = await pickLocalImageFile();
    if (picked == null || picked.bytes.isEmpty) return;
    if (!mounted) return;
    setState(() {
      _pendingPhotoBytes = picked.bytes;
      _pendingPhotoName = picked.name;
    });
  }

  Future<void> _saveProfile({
    required String collection,
    required String docId,
    required String currentPhotoUrl,
  }) async {
    final newName = _nameCtrl.text.trim();
    if (newName.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      String finalPhotoUrl = currentPhotoUrl;
      if (_pendingPhotoBytes != null) {
        final compressed = await compressImageBytes(
          _pendingPhotoBytes!,
          maxWidth: 600,
          quality: 80,
        );
        finalPhotoUrl = await R2StorageService.uploadImageBytes(
          bytes: compressed,
          fileName: _pendingPhotoName ?? 'admin_avatar.jpg',
          contentType: 'image/jpeg',
        );
      }

      final payload = <String, dynamic>{
        'name': newName,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (finalPhotoUrl.isNotEmpty) {
        payload['image_url'] = finalPhotoUrl;
        payload['photoURL'] = finalPhotoUrl;
      }

      if (docId.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection(collection)
            .doc(docId)
            .set(payload, SetOptions(merge: true));
      }

      final authUser = FirebaseAuth.instance.currentUser;
      if (authUser != null) {
        try {
          await authUser.updateDisplayName(newName);
          if (finalPhotoUrl.isNotEmpty) await authUser.updatePhotoURL(finalPhotoUrl);
        } catch (_) {}
      }

      if (collection == 'mother_admin' && _motherDoc != null) {
        _motherDoc!['name'] = newName;
        if (finalPhotoUrl.isNotEmpty) {
          _motherDoc!['image_url'] = finalPhotoUrl;
          _motherDoc!['photoURL'] = finalPhotoUrl;
        }
      }

      if (mounted) {
        setState(() {
          _pendingPhotoBytes = null;
          _pendingPhotoName = null;
          _isSaving = false;
        });
        widget.onProfileUpdated?.call();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('প্রোফাইল সফলভাবে আপডেট হয়েছে!'),
            backgroundColor: Color(0xFF059669),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('আপডেট ব্যর্থ হয়েছে: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);

    return StreamBuilder<List<AdminUserModel>>(
      stream: AdminFirestoreService.instance.getUsersStream(),
      builder: (context, snap) {
        final users = snap.data ?? const [];
        final authUser = FirebaseAuth.instance.currentUser;
        final motherDoc = _motherDoc;
        final bool isMotherMatch = motherDoc != null &&
            (authUser == null ||
                motherDoc['uid'] == authUser.uid ||
                ((motherDoc['email'] ?? '').toString().toLowerCase() == (authUser.email ?? '').toLowerCase()));

        AdminUserModel? userDoc;
        if (!isMotherMatch && authUser != null) {
          final authEmail = (authUser.email ?? '').toLowerCase().trim();
          for (final u in users) {
            if (u.uid == authUser.uid || (authEmail.isNotEmpty && u.email.toLowerCase().trim() == authEmail)) {
              userDoc = u;
              break;
            }
          }
        }

        final String collection = isMotherMatch ? 'mother_admin' : 'users';
        final String docId = isMotherMatch
            ? (motherDoc['uid'] ?? authUser?.uid ?? '').toString()
            : (userDoc?.uid ?? authUser?.uid ?? '');
        final String name = isMotherMatch
            ? (motherDoc['name'] ?? 'মাদার এডমিন').toString().trim()
            : ((userDoc?.name ?? '').trim().isNotEmpty
                ? userDoc!.name.trim()
                : ((authUser?.displayName ?? '').trim().isNotEmpty ? authUser!.displayName!.trim() : 'এডমিন অফিসার'));
        final String designation = isMotherMatch
            ? (motherDoc['designation'] ?? 'মাদার এডমিন').toString().trim()
            : ((userDoc?.occupation ?? '').trim().isNotEmpty && userDoc?.occupation != 'কৃষক'
                ? userDoc!.occupation.trim()
                : 'সুপার এডমিন');
        final String email = isMotherMatch
            ? (motherDoc['email'] ?? authUser?.email ?? '—').toString().trim()
            : ((userDoc?.email ?? '').trim().isNotEmpty ? userDoc!.email : (authUser?.email ?? '—'));
        final String phone = isMotherMatch
            ? (motherDoc['phone'] ?? '—').toString().trim()
            : ((userDoc?.phone ?? '').trim().isNotEmpty ? userDoc!.phone : '—');
        final String photoUrl = isMotherMatch
            ? (motherDoc['photoURL'] ?? motherDoc['image_url'] ?? authUser?.photoURL ?? '').toString().trim()
            : ((userDoc?.photoUrl ?? '').trim().isNotEmpty ? userDoc!.photoUrl!.trim() : (authUser?.photoURL ?? '').trim());
        final DateTime? joinedDate = isMotherMatch
            ? (_parseTs(motherDoc['joinedAt'] ?? motherDoc['createdAt']) ?? authUser?.metadata.creationTime)
            : (userDoc?.createdAt ?? authUser?.metadata.creationTime);
        final String validity = isMotherMatch
            ? (motherDoc['validity'] ?? 'আজীবন').toString().trim()
            : 'আজীবন';

        if (!_initializedName && _motherLoaded) {
          _nameCtrl.text = name;
          _initializedName = true;
        }

        final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : 'এ';

        return SingleChildScrollView(
          padding: EdgeInsets.all(isMobile ? 16 : 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AdminColors.border),
                  boxShadow: const [
                    BoxShadow(color: AdminColors.cardShadow, blurRadius: 16, offset: Offset(0, 6)),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 110,
                      width: double.infinity,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF065F46), Color(0xFF059669), Color(0xFF0D9488), Color(0xFF14B8A6)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Container(
                          margin: const EdgeInsets.all(14),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'এডমিন প্রোফাইল',
                            style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.end,
                            spacing: 16,
                            runSpacing: 12,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Transform.translate(
                                    offset: const Offset(0, -28),
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: 84,
                                          height: 84,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            gradient: const LinearGradient(colors: [Color(0xFF059669), Color(0xFF0D9488)]),
                                            border: Border.all(color: Colors.white, width: 4),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withOpacity(0.16),
                                                blurRadius: 14,
                                                offset: const Offset(0, 6),
                                              ),
                                            ],
                                          ),
                                          child: ClipOval(
                                            child: _pendingPhotoBytes != null
                                                ? Image.memory(_pendingPhotoBytes!, fit: BoxFit.cover)
                                                : (photoUrl.isNotEmpty
                                                    ? Image.network(
                                                        photoUrl,
                                                        fit: BoxFit.cover,
                                                        errorBuilder: (_, __, ___) => Center(
                                                          child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                                                        ),
                                                      )
                                                    : Center(
                                                        child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                                                      )),
                                          ),
                                        ),
                                        Positioned(
                                          bottom: 2,
                                          right: 2,
                                          child: Container(
                                            width: 24,
                                            height: 24,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF1D9BF0),
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 2.5),
                                            ),
                                            child: const Icon(Icons.check_rounded, color: Colors.white, size: 13),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                                      Text(designation, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF059669))),
                                    ],
                                  ),
                                ],
                              ),
                              OutlinedButton.icon(
                                onPressed: _isSaving ? null : _pickPhotoLocally,
                                icon: const Icon(Icons.camera_alt_rounded, size: 16),
                                label: const Text('নতুন ছবি সিলেক্ট করুন'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF047857),
                                  backgroundColor: const Color(0xFFECFDF5),
                                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _infoBox('ইমেইল', email),
                              _infoBox('মোবাইল নাম্বার', phone),
                              _infoBox('জয়েন্টকাল', _formatDate(joinedDate)),
                              _infoBox('মেয়াদকাল', validity, highlight: true),
                            ],
                          ),
                          const Divider(height: 32),
                          const Text('প্রোফাইল তথ্য আপডেট', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AdminColors.textPrimary)),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _nameCtrl,
                            decoration: InputDecoration(
                              labelText: 'পূর্ণ নাম *',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                            ),
                          ),
                          if (_pendingPhotoBytes != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFBFDBFE)),
                              ),
                              child: const Text(
                                'নতুন ছবি প্রিভিউতে আছে। "সংরক্ষণ করুন" বাটনে ক্লিক করলে অটো-কম্প্রেস হয়ে R2-তে আপলোড হবে।',
                                style: TextStyle(color: Color(0xFF1D4ED8), fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: _isSaving
                                ? null
                                : () => _saveProfile(collection: collection, docId: docId, currentPhotoUrl: photoUrl),
                            icon: const Icon(Icons.save_rounded, size: 18),
                            label: Text(_isSaving ? 'সংরক্ষণ হচ্ছে...' : 'সংরক্ষণ করুন'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF059669),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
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
        );
      },
    );
  }

  Widget _infoBox(String label, String value, {bool highlight = false}) {
    return Container(
      width: 180,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: highlight ? const Color(0xFFA7F3D0) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: highlight ? const Color(0xFF047857) : AdminColors.textMuted),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: highlight ? const Color(0xFF065F46) : const Color(0xFF0F172A)),
          ),
        ],
      ),
    );
  }
}
