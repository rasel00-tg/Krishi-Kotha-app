import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/constants/admin_colors.dart';
import '../../core/responsive/responsive_layout.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_firestore_service.dart';

class AdminHeader extends StatefulWidget {
  final String title;
  final VoidCallback? onMenuPressed;

  const AdminHeader({
    super.key,
    required this.title,
    this.onMenuPressed,
  });

  @override
  State<AdminHeader> createState() => _AdminHeaderState();
}

class _AdminHeaderState extends State<AdminHeader> {
  Map<String, dynamic>? _motherAdminDoc;
  bool _motherAdminChecked = false;
  bool _canSetupMotherAdmin = false;

  @override
  void initState() {
    super.initState();
    _checkMotherAdminStatus();
  }

  Future<void> _checkMotherAdminStatus() async {
    try {
      final snap = await FirebaseFirestore.instance.collection('mother_admin').limit(1).get();
      if (!mounted) return;
      if (snap.docs.isEmpty) {
        setState(() {
          _motherAdminDoc = null;
          _motherAdminChecked = true;
          _canSetupMotherAdmin = true;
        });
      } else {
        setState(() {
          _motherAdminDoc = snap.docs.first.data();
          _motherAdminChecked = true;
          _canSetupMotherAdmin = false;
        });
      }
    } catch (e) {
      debugPrint('Mother admin check notice: $e');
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

  Future<void> _openMotherAdminSetupDialog() async {
    if (!_canSetupMotherAdmin) return;
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final pwdCtrl = TextEditingController();
    bool obscurePwd = true;
    bool isSubmitting = false;
    String? errorMsg;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> submit() async {
              final name = nameCtrl.text.trim();
              final phone = phoneCtrl.text.trim();
              final email = emailCtrl.text.trim();
              final password = pwdCtrl.text;

              if (name.isEmpty || phone.isEmpty || email.isEmpty || password.isEmpty) {
                setModalState(() => errorMsg = 'সবগুলো তথ্য পূরণ করা আবশ্যক।');
                return;
              }
              if (!RegExp(r'^[0-9]{10,15}$').hasMatch(phone)) {
                setModalState(() => errorMsg = 'সঠিক ইংরেজি সংখ্যায় (0-9) মোবাইল নাম্বার দিন।');
                return;
              }
              if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                setModalState(() => errorMsg = 'বৈধ ইমেইল অ্যাড্রেস প্রদান করুন।');
                return;
              }
              if (password.length < 6) {
                setModalState(() => errorMsg = 'পাসওয়ার্ড কমপক্ষে 6 অক্ষরের হতে হবে।');
                return;
              }

              setModalState(() {
                isSubmitting = true;
                errorMsg = null;
              });

              try {
                final existing = await FirebaseFirestore.instance.collection('mother_admin').limit(1).get();
                if (existing.docs.isNotEmpty) {
                  if (mounted) {
                    setState(() {
                      _motherAdminDoc = existing.docs.first.data();
                      _canSetupMotherAdmin = false;
                    });
                  }
                  if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                  return;
                }

                final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
                  email: email,
                  password: password,
                );
                final uid = cred.user!.uid;
                try {
                  await cred.user!.updateDisplayName(name);
                } catch (_) {}

                final data = <String, dynamic>{
                  'uid': uid,
                  'name': name,
                  'phone': phone,
                  'email': email,
                  'role': 'mother_admin',
                  'isMotherAdmin': true,
                  'designation': 'মাদার এডমিন',
                  'validity': 'আজীবন',
                  'joinedAt': FieldValue.serverTimestamp(),
                  'createdAt': FieldValue.serverTimestamp(),
                };

                await FirebaseFirestore.instance.collection('mother_admin').doc(uid).set(data);

                if (mounted) {
                  setState(() {
                    _motherAdminDoc = {
                      ...data,
                      'joinedAt': DateTime.now(),
                      'createdAt': DateTime.now(),
                    };
                    _canSetupMotherAdmin = false;
                  });
                }
                if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('মাদার এডমিন সফলভাবে তৈরি হয়েছে! সম্পূর্ণ ফুল এক্সেস চালু করা হয়েছে।'),
                      backgroundColor: Color(0xFF059669),
                    ),
                  );
                }
              } catch (e) {
                setModalState(() {
                  isSubmitting = false;
                  errorMsg = e.toString().replaceFirst('Exception: ', '');
                });
              }
            }

            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF065F46), Color(0xFF059669), Color(0xFF0D9488)],
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 19),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'মাদার এডমিন সেটআপ (ওয়ান-টাইম)',
                                  style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  'শুধুমাত্র একবারই মাদার এডমিন তৈরি করা যাবে',
                                  style: TextStyle(color: Colors.white70, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                            icon: const Icon(Icons.close_rounded, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextField(
                            controller: nameCtrl,
                            decoration: InputDecoration(
                              labelText: 'নাম (পূর্ণ নাম) *',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              labelText: 'মোবাইল নাম্বার (ইংরেজি 0-9) *',
                              hintText: '01XXXXXXXXX',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: InputDecoration(
                              labelText: 'ইমেইল *',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: pwdCtrl,
                            obscureText: obscurePwd,
                            decoration: InputDecoration(
                              labelText: 'পাসওয়ার্ড (কমপক্ষে 6 অক্ষর) *',
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                              suffixIcon: IconButton(
                                icon: Icon(obscurePwd ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                                onPressed: () => setModalState(() => obscurePwd = !obscurePwd),
                              ),
                            ),
                          ),
                          if (errorMsg != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFFECACA)),
                              ),
                              child: Text(
                                errorMsg!,
                                style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                                child: const Text('বাতিল'),
                              ),
                              const SizedBox(width: 8),
                              ElevatedButton(
                                onPressed: isSubmitting ? null : submit,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF059669),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                child: Text(isSubmitting ? 'তৈরি হচ্ছে...' : 'মাদার এডমিন তৈরি করুন'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);

    return StreamBuilder<List<AdminUserModel>>(
      stream: AdminFirestoreService().getUsersStream(),
      builder: (context, snapshot) {
        final users = snapshot.data ?? const [];
        final authUser = FirebaseAuth.instance.currentUser;

        final motherDoc = _motherAdminDoc;
        final bool isMotherMatch = motherDoc != null &&
            (authUser == null ||
                motherDoc['uid'] == authUser.uid ||
                ((motherDoc['email'] ?? '').toString().toLowerCase() == (authUser.email ?? '').toLowerCase()));

        AdminUserModel? adminDoc;
        if (!isMotherMatch && authUser != null) {
          final authEmail = (authUser.email ?? '').toLowerCase().trim();
          for (final u in users) {
            if (u.uid == authUser.uid || (authEmail.isNotEmpty && u.email.toLowerCase().trim() == authEmail)) {
              adminDoc = u;
              break;
            }
          }
        }

        final String adminName;
        final String adminDesignation;
        final String photoUrl;
        final DateTime? joinedDate;
        final String validityText;

        if (isMotherMatch) {
          adminName = (motherDoc['name'] ?? 'মাদার এডমিন').toString().trim();
          adminDesignation = (motherDoc['designation'] ?? 'মাদার এডমিন').toString().trim();
          photoUrl = (motherDoc['photoURL'] ?? motherDoc['image_url'] ?? authUser?.photoURL ?? '').toString().trim();
          joinedDate = _parseTs(motherDoc['joinedAt'] ?? motherDoc['createdAt']) ?? authUser?.metadata.creationTime;
          validityText = (motherDoc['validity'] ?? 'আজীবন').toString().trim();
        } else {
          adminName = (adminDoc != null && adminDoc.name.trim().isNotEmpty)
              ? adminDoc.name.trim()
              : ((authUser?.displayName ?? '').trim().isNotEmpty ? authUser!.displayName!.trim() : 'এডমিন অফিসার');
          final rawOcc = (adminDoc?.occupation ?? '').trim();
          adminDesignation = (rawOcc.isNotEmpty && rawOcc != 'কৃষক') ? rawOcc : 'সুপার এডমিন';
          photoUrl = (adminDoc?.photoUrl ?? '').trim().isNotEmpty
              ? adminDoc!.photoUrl!.trim()
              : (authUser?.photoURL ?? '').trim();
          joinedDate = adminDoc?.createdAt ?? authUser?.metadata.creationTime;
          validityText = 'আজীবন';
        }

        final initial = adminName.isNotEmpty ? adminName.characters.first.toUpperCase() : 'এ';
        final joinedText = _formatDate(joinedDate);

        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: AdminColors.border, width: 1)),
            boxShadow: [
              BoxShadow(
                color: Color(0x0D0F172A),
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Compact Abstract Gradient Cover Banner
              Container(
                height: isMobile ? 44 : 52,
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF065F46), Color(0xFF059669), Color(0xFF0D9488), Color(0xFF14B8A6)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: 40,
                      top: -20,
                      child: Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withOpacity(0.10),
                        ),
                      ),
                    ),
                    if (isMobile)
                      Positioned(
                        left: 8,
                        top: 4,
                        child: IconButton(
                          icon: const Icon(Icons.menu_rounded, color: Colors.white),
                          onPressed: onMenuPressed,
                          tooltip: 'মেনু খুলুন',
                        ),
                      ),
                    if (isMobile && _motherAdminChecked && _canSetupMotherAdmin)
                      Positioned(
                        right: 10,
                        top: 6,
                        child: TextButton.icon(
                          onPressed: _openMotherAdminSetupDialog,
                          icon: const Icon(Icons.workspace_premium_rounded, color: Colors.white, size: 15),
                          label: const Text(
                            'মাদার এডমিন সেটআপ',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                          ),
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.white.withOpacity(0.2),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Profile Row
              Padding(
                padding: EdgeInsets.fromLTRB(isMobile ? 16 : 24, 0, isMobile ? 16 : 24, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Overlapping Circular Avatar + Blue Verified Checkmark Badge
                    Transform.translate(
                      offset: const Offset(0, -18),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: isMobile ? 54 : 60,
                            height: isMobile ? 54 : 60,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [Color(0xFF059669), Color(0xFF0D9488)],
                              ),
                              border: Border.all(color: Colors.white, width: 3.5),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.15),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: photoUrl.isNotEmpty
                                  ? Image.network(
                                      photoUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Center(
                                        child: Text(
                                          initial,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 20,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    )
                                  : Center(
                                      child: Text(
                                        initial,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1D9BF0),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: const Icon(Icons.check_rounded, color: Colors.white, size: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Name & Designation
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              adminName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              adminDesignation,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF059669),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Right Info Badges: One-Time Mother Admin Setup + Join Date & Validity
                    if (!isMobile) ...[
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_motherAdminChecked && _canSetupMotherAdmin) ...[
                              ElevatedButton.icon(
                                onPressed: _openMotherAdminSetupDialog,
                                icon: const Icon(Icons.workspace_premium_rounded, size: 15),
                                label: const Text(
                                  'মাদার এডমিন সেটআপ (ওয়ান-টাইম)',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF059669),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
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
                                  const Icon(Icons.event_available_rounded, size: 14, color: Color(0xFF059669)),
                                  const SizedBox(width: 6),
                                  Text(
                                    'জয়েন্টকাল: $joinedText',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF334155),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFA7F3D0)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.verified_user_rounded, size: 14, color: Color(0xFF059669)),
                                  const SizedBox(width: 6),
                                  Text(
                                    'মেয়াদকাল: $validityText',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF047857),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
