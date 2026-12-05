import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_strings.dart';
import '../../core/utils/bangla_number_converter.dart';
import '../../core/widgets/app_warning_dialog.dart';
import '../../data/services/password_reset_email_service.dart';
import '../../global_popup/global_popup.dart';
import 'reset_password_screen.dart';

class ForgotPasswordScreen extends StatefulWidget {
  final String? initialIdentifier;
  const ForgotPasswordScreen({super.key, this.initialIdentifier});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  // Read Optimization: Cache app_config stream
  static final Stream<DocumentSnapshot<Map<String, dynamic>>> _appConfigStream =
      FirebaseFirestore.instance
          .collection('settings')
          .doc('app_config')
          .snapshots();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneSearchController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _isSending = false;
  bool _showPhoneSearch = false;
  String? _resolvedUid;
  String _resolvedName = '';
  Map<String, dynamic>? _resolvedUserData;

  // ফিক্সড ও অপরিবর্তনশীল ফন্ট স্টাইল (টাইপিংয়ের সময় কোনো ঝাঁকুনি বা সাইজ পরিবর্তন হবে না)
  static const TextStyle _inputTextStyle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15.0,
    height: 1.25,
    fontWeight: FontWeight.normal,
    color: AppColors.textPrimary,
  );

  static const StrutStyle _inputStrutStyle = StrutStyle(
    fontFamily: 'Roboto',
    fontSize: 15.0,
    height: 1.25,
    forceStrutHeight: true,
  );

  @override
  void dispose() {
    _emailController.dispose();
    _phoneSearchController.dispose();
    super.dispose();
  }

  String _generateSecureToken() {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(32, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<void> _searchEmailByPhone() async {
    final rawPhone = _phoneSearchController.text.trim().replaceAll(RegExp(r'\s+'), '');
    final digitsOnly = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.length < 6) {
      GlobalPopup.warning(
        context,
        title: 'অবৈধ নম্বর',
        message: 'অনুগ্রহ করে সঠিক মোবাইল নম্বর লিখুন।',
        useRootNavigator: true,
      );
      return;
    }

    FocusScope.of(context).unfocus();
    GlobalPopup.showLoading(context, message: 'একাউন্ট খোঁজা হচ্ছে...');

    try {
      QuerySnapshot<Map<String, dynamic>> snap = await FirebaseFirestore.instance
          .collection('users')
          .where('phone', isEqualTo: rawPhone)
          .limit(1)
          .get();

      if (snap.docs.isEmpty && rawPhone.startsWith('01')) {
        snap = await FirebaseFirestore.instance
            .collection('users')
            .where('phone', isEqualTo: '+88$rawPhone')
            .limit(1)
            .get();
      } else if (snap.docs.isEmpty && rawPhone.startsWith('+880')) {
        snap = await FirebaseFirestore.instance
            .collection('users')
            .where('phone', isEqualTo: rawPhone.substring(3))
            .limit(1)
            .get();
      }

      if (!mounted) return;
      GlobalPopup.hideLoading(context);

      if (snap.docs.isEmpty) {
        GlobalPopup.warning(
          context,
          title: 'একাউন্ট পাওয়া যায়নি',
          message: 'এই মোবাইল নম্বরে কোনো নিবন্ধিত একাউন্ট পাওয়া যায়নি।',
          useRootNavigator: true,
        );
        return;
      }

      final doc = snap.docs.first;
      final data = doc.data();
      final foundEmail = (data['email'] ?? '').toString().trim();

      if (foundEmail.isEmpty) {
        GlobalPopup.warning(
          context,
          title: 'ইমেইল যুক্ত নেই',
          message: 'এই একাউন্টে কোনো ইমেইল যুক্ত করা নেই। অনুগ্রহ করে সাপোর্টে যোগাযোগ করুন।',
          useRootNavigator: true,
        );
        return;
      }

      setState(() {
        _resolvedUid = doc.id;
        _resolvedUserData = data;
        _resolvedName = (data['name'] ?? '').toString();
        _emailController.text = foundEmail;
        _showPhoneSearch = false;
      });

      GlobalPopup.success(
        context,
        title: 'ইমেইল পাওয়া গেছে!',
        message: 'আপনার নিবন্ধিত ইমেইলটি পাওয়া গেছে! এখন রিসেট লিংক পাঠান।',
        useRootNavigator: true,
      );
    } catch (e) {
      if (mounted) {
        GlobalPopup.hideLoading(context);
        GlobalPopup.error(
          context,
          title: 'ত্রুটি',
          message: 'একাউন্ট খুঁজতে সমস্যা হয়েছে: $e',
          useRootNavigator: true,
        );
      }
    } finally {
      if (mounted) GlobalPopup.hideLoading(context);
    }
  }

  Future<void> _submitReset() async {
    final email = _emailController.text.trim().toLowerCase();

    if (email.isEmpty || !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      GlobalPopup.warning(
        context,
        title: 'সঠিক ইমেইল দিন',
        message: 'অনুগ্রহ করে আপনার নিবন্ধিত সঠিক ইমেইল এড্রেস লিখুন।',
        useRootNavigator: true,
      );
      return;
    }

    FocusScope.of(context).unfocus();
    GlobalPopup.showLoading(context, message: 'একাউন্ট যাচাই করা হচ্ছে...');

    try {
      // ১. Firestore users কালেকশনে .limit(1) দিয়ে একাউন্ট যাচাই
      if (_resolvedUid == null ||
          (_resolvedUserData?['email'] ?? '').toString().trim().toLowerCase() != email) {
        var snap = await FirebaseFirestore.instance
            .collection('users')
            .where('email', isEqualTo: email)
            .limit(1)
            .get();
        if (snap.docs.isEmpty && _emailController.text.trim() != email) {
          snap = await FirebaseFirestore.instance
              .collection('users')
              .where('email', isEqualTo: _emailController.text.trim())
              .limit(1)
              .get();
        }
        if (snap.docs.isEmpty) {
          if (mounted) GlobalPopup.hideLoading(context);
          if (mounted) {
            GlobalPopup.warning(
              context,
              title: 'একাউন্ট পাওয়া যায়নি',
              message:
                  'এই ইমেইল দিয়ে কোনো নিবন্ধিত একাউন্ট পাওয়া যায়নি। ইমেইল ভুলে গেলে মোবাইল নম্বর দিয়ে খুঁজুন।',
              useRootNavigator: true,
            );
          }
          return;
        }
        final doc = snap.docs.first;
        _resolvedUid = doc.id;
        _resolvedUserData = doc.data();
        _resolvedName = (_resolvedUserData?['name'] ?? '').toString();
      }

      // ২. ডুয়াল রেট-লিমিট চেক (Firestore + SharedPreferences: প্রতি 1 ঘন্টায় 1 বার)
      final prefs = await SharedPreferences.getInstance();
      final localSentMs = prefs.getInt('kk_pwd_reset_sent_${_resolvedUid!}') ?? 0;
      int? cloudSentMs;
      final rawTs = _resolvedUserData?['lastPasswordResetSentAt'] ??
          _resolvedUserData?['lastPasswordReset'];
      if (rawTs is Timestamp) {
        cloudSentMs = rawTs.millisecondsSinceEpoch;
      } else if (rawTs is String) {
        cloudSentMs = DateTime.tryParse(rawTs)?.millisecondsSinceEpoch;
      }
      final latestMs = [localSentMs, cloudSentMs ?? 0].reduce((a, b) => a > b ? a : b);
      final extraAllowance =
          (_resolvedUserData?['passwordResetExtraAllowance'] as num?)?.toInt() ?? 0;
      if (latestMs > 0) {
        final elapsedMs = DateTime.now().millisecondsSinceEpoch - latestMs;
        if (elapsedMs < 3600000 && extraAllowance <= 0) {
          final remMin = ((3600000 - elapsedMs) / 60000).ceil().clamp(1, 60);
          if (mounted) GlobalPopup.hideLoading(context);
          if (mounted) {
            GlobalPopup.warning(
              context,
              title: 'রিকোয়েস্ট সীমাবদ্ধ',
              message:
                  'প্রতি 1 ঘন্টায় মাত্র 1 বার রিসেট লিংক পাঠানো যায়। অনুগ্রহ করে আরও $remMin মিনিট পর চেষ্টা করুন।',
              useRootNavigator: true,
            );
          }
          return;
        }
      }

      if (mounted) GlobalPopup.hideLoading(context);
      if (!mounted) return;

      // ৩. কনফার্মেশন Global Popup (হুট করে লিংক পাঠাবে না)
      final displayName = _resolvedName.isNotEmpty ? _resolvedName : 'কৃষক ভাই';
      final confirmed = await GlobalPopup.showConfirm(
        context,
        title: 'একাউন্ট পাওয়া গেছে',
        message:
            'এই ইমেইল ($email) দিয়ে একাউন্ট পাওয়া গেছে (নাম: $displayName)। আপনি কি এখন পাসওয়ার্ড রিসেট কোড পাঠাতে চান?',
        confirmText: 'হ্যাঁ, কোড পাঠান',
        cancelText: 'বাতিল',
        useRootNavigator: true,
      );

      if (confirmed != true || !mounted) return;

      GlobalPopup.showLoading(context, message: 'রিসেট কোড পাঠানো হচ্ছে...');

      final token = _generateSecureToken();
      final rng = Random.secure();
      int digitLength = 8;
      String resetCode = '';
      while (resetCode.isEmpty) {
        for (int attempt = 0; attempt < 5; attempt++) {
          final buf = StringBuffer()..write(1 + rng.nextInt(9));
          for (int i = 1; i < digitLength; i++) {
            buf.write(rng.nextInt(10));
          }
          final candidate = buf.toString();
          final dup = await FirebaseFirestore.instance
              .collection('users')
              .where('passwordResetCode', isEqualTo: candidate)
              .limit(1)
              .get();
          if (dup.docs.isEmpty) {
            resetCode = candidate;
            break;
          }
        }
        if (resetCode.isEmpty) digitLength++;
      }
      final expiresAtMs =
          DateTime.now().millisecondsSinceEpoch + (30 * 60 * 1000);

      await FirebaseFirestore.instance
          .collection('users')
          .doc(_resolvedUid!)
          .update({
        'passwordResetCode': resetCode,
        'passwordResetCodeLength': digitLength,
        'passwordResetUsed': false,
        'passwordResetToken': token,
        'passwordResetExpiresAt': expiresAtMs,
        'lastPasswordResetSentAt': FieldValue.serverTimestamp(),
        'lastPasswordReset': FieldValue.serverTimestamp(),
      });

      await prefs.setInt(
        'kk_pwd_reset_sent_${_resolvedUid!}',
        DateTime.now().millisecondsSinceEpoch,
      );

      await PasswordResetEmailService.sendResetEmail(
        toEmail: email,
        userName: _resolvedName,
        uid: _resolvedUid!,
        token: token,
        resetCode: resetCode,
      );

      if (!mounted) return;
      GlobalPopup.hideLoading(context);

      await GlobalPopup.success(
        context,
        title: 'রিসেট কোড ও লিংক পাঠানো হয়েছে!',
        message:
            'আপনার নিবন্ধিত ইমেইলে ৬-সংখ্যার রিসেট কোড ও লিংক পাঠানো হয়েছে। অনুগ্রহ করে ইনবক্স (বা স্প্যাম ফোল্ডার) চেক করুন।',
        useRootNavigator: true,
      );
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ResetPasswordScreen(
              uid: _resolvedUid!,
              token: token,
              initialEmail: email,
            ),
          ),
        );
      }
    } on StateError catch (se) {
      if (mounted) {
        GlobalPopup.hideLoading(context);
        if (se.message == 'EMAILJS_NOT_CONFIGURED') {
          GlobalPopup.warning(
            context,
            title: 'কাস্টম ইমেইল কনফিগার প্রয়োজন',
            message:
                'সুন্দর HTML ইমেইল পাঠাতে অনুগ্রহ করে EmailJS (serviceId, templateId, publicKey) সেট করুন।',
            useRootNavigator: true,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        GlobalPopup.hideLoading(context);
        GlobalPopup.error(
          context,
          title: 'ব্যর্থ হয়েছে!',
          message: 'পাসওয়ার্ড রিসেট ইমেইল পাঠানো সম্ভব হয়নি: $e',
          useRootNavigator: true,
        );
      }
    } finally {
      if (mounted) GlobalPopup.hideLoading(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'পাসওয়ার্ড রিসেট',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textPrimary, size: 20),
          onPressed: () => Navigator.pop(context),
          tooltip: 'ফিরে যান',
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),

                // ================= লোগো (NO CONTAINER, NO BORDER, NO SHADOW) =================
                Center(
                  child: SizedBox(
                    width: 80,
                    height: 80,
                    child: Image.asset(
                      'assets/icons/pnglogo.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.eco_rounded,
                        size: 70,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // হেডিং
                const Center(
                  child: Text(
                    'পাসওয়ার্ড রিসেট',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                const Center(
                  child: Text(
                    'আপনার নিবন্ধিত জিমেইল এড্রেস লিখুন, একটি পাসওয়ার্ড রিসেট লিঙ্ক পাঠানো হবে',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                // ১. "পাসওয়ার্ড ভুলে গেছেন?" পেজে "জিমেইল ভুলে গেছেন?" বাটন ও ইনপুট ফিল্ড
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'আপনার নিবন্ধিত জিমেইল এড্রেস *',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _showPhoneSearch = !_showPhoneSearch),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'জিমেইল ভুলে গেছেন?',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  style: _inputTextStyle,
                  strutStyle: _inputStrutStyle,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'আপনার নিবন্ধিত ইমেইল লিখুন',
                    hintStyle: const TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 14.5,
                      color: AppColors.textMuted,
                      height: 1.25,
                      fontWeight: FontWeight.normal,
                    ),
                    prefixIcon: const Icon(
                      Icons.email_outlined,
                      color: AppColors.primary,
                      size: 22,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFCFD8DC)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFCFD8DC)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
                    ),
                  ),
                ),

                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showPhoneSearch = !_showPhoneSearch),
                    icon: const Icon(Icons.phone_android_rounded, size: 16, color: Color(0xFF0F766E)),
                    label: const Text(
                      'ইমেইল ভুলে গেছেন? মোবাইল নম্বর দিয়ে খুঁজুন',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ResetPasswordScreen(
                            uid: _resolvedUid ?? '',
                            token: '',
                            initialEmail: _emailController.text.trim(),
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.vpn_key_outlined, size: 16, color: Color(0xFF0284C7)),
                    label: const Text(
                      'কোড পেয়েছেন? নতুন পাসওয়ার্ড সেট করুন',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0284C7),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),

                if (_showPhoneSearch) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF86EFAC)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _phoneSearchController,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              hintText: 'আপনার নিবন্ধিত মোবাইল নম্বর লিখুন',
                              hintStyle: TextStyle(fontSize: 12.5),
                              isDense: true,
                              border: InputBorder.none,
                              prefixIcon: Icon(Icons.phone_rounded, size: 18, color: Color(0xFF0F766E)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: _searchEmailByPhone,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('খুঁজুন', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.security_rounded, size: 18, color: Color(0xFF0F766E)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'নির্দেশনা: প্রতি 1 ঘন্টায় সর্বোচ্চ 1 বার পাসওয়ার্ড রিসেট লিংক পাঠানো যাবে।',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF065F46),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // চওড়া "রিসেট লিঙ্ক পাঠান" বাটন
                Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2E7D32), Color(0xFF1B5E20)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF2E7D32).withOpacity(0.32),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ElevatedButton(
                    onPressed: _isSending ? null : _submitReset,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: _isSending
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'রিসেট লিঙ্ক পাঠান',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(width: 8),
                              Icon(Icons.send_rounded, color: Colors.white, size: 18),
                            ],
                          ),
                  ),
                ),

                const SizedBox(height: 24),

                // Back to Login Link
                Center(
                  child: TextButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.primary),
                    label: const Text(
                      'লগইন পেজে ফিরে যান',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 30),

                // রিয়েল-টাইম ডেটা স্ট্রিম (StreamBuilder)
                StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: _appConfigStream,
                  builder: (context, snapshot) {
                    final appVer = (snapshot.hasData &&
                            snapshot.data?.data() != null &&
                            snapshot.data!.data()!['version'] != null)
                        ? snapshot.data!.data()!['version'].toString()
                        : AppStrings.appVersion;

                    return Text(
                      appVer,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF9E9E9E),
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.2,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ১ ও ৩. "পাসওয়ার্ড ভুলে গেছেন?" স্ক্রিনের কাস্টম "জিমেইল ভুলে গেছেন?" ডায়ালগ
class _ForgotGmailDialog extends StatefulWidget {
  final ValueChanged<String>? onGmailRecovered;

  const _ForgotGmailDialog({this.onGmailRecovered});

  @override
  State<_ForgotGmailDialog> createState() => _ForgotGmailDialogState();
}

class _ForgotGmailDialogState extends State<_ForgotGmailDialog> {
  final TextEditingController _phoneController = TextEditingController();
  bool _isSearching = false;
  bool _isSendingReset = false;
  String? _foundFullEmail;
  String? _maskedEmail;
  String? _userDocId;
  int? _cooldownRemainingMinutes;
  String? _errorMessage;

  static const TextStyle _dialogInputTextStyle = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 15.0,
    height: 1.25,
    fontWeight: FontWeight.w500,
    color: AppColors.textPrimary,
  );

  static const StrutStyle _dialogInputStrutStyle = StrutStyle(
    fontFamily: 'Roboto',
    fontSize: 15.0,
    height: 1.25,
    forceStrutHeight: true,
  );

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  // ইমেইলের প্রথম ৩টি ও শেষের ৪টি অক্ষর দৃশ্যমান রেখে মাঝখানের সমস্ত অক্ষর মাস্কিং (****) করা
  String _maskEmail(String email) {
    final clean = email.trim().toLowerCase();
    final atIndex = clean.indexOf('@');
    if (atIndex <= 1) return clean;
    final namePart = clean.substring(0, atIndex);
    final domainPart = clean.substring(atIndex);

    if (namePart.length > 7) {
      final prefix = namePart.substring(0, 3);
      final suffix = namePart.substring(namePart.length - 4);
      return '$prefix****$suffix$domainPart';
    } else if (namePart.length > 4) {
      final prefix = namePart.substring(0, 2);
      final suffix = namePart.substring(namePart.length - 2);
      return '$prefix****$suffix$domainPart';
    } else if (namePart.length > 2) {
      return '${namePart[0]}****${namePart[namePart.length - 1]}$domainPart';
    } else {
      return '${namePart[0]}****$domainPart';
    }
  }

  Future<void> _searchGmailByPhone() async {
    final phone = _phoneController.text.trim();
    final cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanPhone.length != 11 || !cleanPhone.startsWith('01')) {
      setState(() {
        _errorMessage = 'সঠিক ১১ ডিজিটের বাংলাদেশী মোবাইল নম্বর লিখুন (যেমন: 017XXXXXXXX)';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isSearching = true;
      _errorMessage = null;
      _foundFullEmail = null;
      _maskedEmail = null;
      _cooldownRemainingMinutes = null;
    });

    try {
      final altPhone = '+88$cleanPhone';
      QuerySnapshot<Map<String, dynamic>> query = await FirebaseFirestore.instance
          .collection('users')
          .where('phone', isEqualTo: cleanPhone)
          .limit(1)
          .get()
          .timeout(const Duration(seconds: 8));

      if (query.docs.isEmpty) {
        query = await FirebaseFirestore.instance
            .collection('users')
            .where('phone', isEqualTo: altPhone)
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 8));
      }

      if (query.docs.isEmpty) {
        if (mounted) {
          setState(() {
            _isSearching = false;
            _errorMessage = 'এই মোবাইল নম্বরে কোনো নিবন্ধিত একাউন্ট পাওয়া যায়নি!';
          });
        }
        return;
      }

      final doc = query.docs.first;
      final data = doc.data();
      final email = (data['email'] as String?)?.trim();

      if (email == null || email.isEmpty) {
        if (mounted) {
          setState(() {
            _isSearching = false;
            _errorMessage = 'এই একাউন্টে কোনো নিবন্ধিত জিমেইল যুক্ত নেই!';
          });
        }
        return;
      }

      // ১ ঘণ্টার কঠোর রেট-লিমিট (Rate Limiting) যাচাই
      int? remainingMinutes;
      final lastResetRaw = data['lastPasswordReset'];
      DateTime? lastReset;
      if (lastResetRaw is Timestamp) {
        lastReset = lastResetRaw.toDate();
      } else if (lastResetRaw is String) {
        lastReset = DateTime.tryParse(lastResetRaw);
      }

      if (lastReset != null) {
        final diff = DateTime.now().difference(lastReset);
        if (diff.inMinutes < 60) {
          remainingMinutes = 60 - diff.inMinutes;
        }
      }

      if (mounted) {
        setState(() {
          _isSearching = false;
          _foundFullEmail = email;
          _maskedEmail = _maskEmail(email);
          _userDocId = doc.id;
          _cooldownRemainingMinutes = remainingMinutes;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'তথ্য অনুসন্ধানে সমস্যা হয়েছে। অনুগ্রহ করে ইন্টারনেট সংযোগ চেক করুন।';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSearching = false;
        });
      }
    }
  }

  Future<void> _sendPasswordResetEmail() async {
    if (_foundFullEmail == null || _userDocId == null) return;

    if (_cooldownRemainingMinutes != null && _cooldownRemainingMinutes! > 0) {
      final bnMin = BanglaNumberConverter.toBangla(_cooldownRemainingMinutes.toString());
      showAppWarningDialog(
        context,
        title: 'অপেক্ষা করুন!',
        message: 'আপনি সম্প্রতি পাসওয়ার্ড রিসেট লিংক পাঠিয়েছেন। নতুন রিকোয়েস্টের জন্য অনুগ্রহ করে আরো $bnMin মিনিট অপেক্ষা করুন।',
      );
      return;
    }

    setState(() {
      _isSendingReset = true;
    });

    try {
      // Firebase Auth দিয়ে সরাসরি পাসওয়ার্ড রিসেট লিংক প্রেরণ
      await FirebaseAuth.instance.sendPasswordResetEmail(email: _foundFullEmail!);

      // ফায়ারস্টোরে টাইমস্ট্যাম্প সংরক্ষণ
      await FirebaseFirestore.instance.collection('users').doc(_userDocId!).update({
        'lastPasswordReset': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      setState(() {
        _cooldownRemainingMinutes = 60;
      });

      final recovered = _foundFullEmail!;
      final masked = _maskedEmail ?? recovered;

      Navigator.pop(context); // ডায়ালগ ক্লোজ

      widget.onGmailRecovered?.call(recovered);

      if (context.mounted) {
        showAppSuccessDialog(
          context,
          title: 'রিসেট লিঙ্ক পাঠানো হয়েছে!',
          message: 'আপনার ($masked) জিমেইল ঠিকানায় অফিশিয়াল পাসওয়ার্ড রিসেট লিংক পাঠানো হয়েছে। ইনবক্স অথবা স্প্যাম ফোল্ডার চেক করুন।',
          autoDismiss: false,
        );
      }
    } on FirebaseAuthException catch (e) {
      if (!context.mounted) return;
      String errMsg = 'পাসওয়ার্ড রিসেট ইমেইল পাঠানো সম্ভব হয়নি।';
      if (e.code == 'user-not-found') {
        errMsg = 'এই জিমেইল ঠিকানায় কোনো একাউন্ট পাওয়া যায়নি!';
      } else if (e.code == 'too-many-requests') {
        errMsg = 'অতিরিক্ত চেষ্টার কারণে সাময়িকভাবে ব্লক করা হয়েছে। কিছুক্ষণ পর চেষ্টা করুন।';
      } else if (e.code == 'network-request-failed') {
        errMsg = 'ইন্টারনেট সংযোগ চেক করুন এবং পুনরায় চেষ্টা করুন।';
      }
      showAppFailureDialog(context, title: 'ব্যর্থ হয়েছে!', message: errMsg);
    } catch (e) {
      if (!context.mounted) return;
      showAppFailureDialog(context, title: 'ব্যর্থ হয়েছে!', message: 'ত্রুটি ঘটেছে: $e');
    } finally {
      if (mounted) {
        setState(() => _isSendingReset = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      elevation: 10,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Row with Close Icon
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.mark_email_unread_rounded, color: AppColors.primary, size: 22),
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'জিমেইল পুনরুদ্ধার',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary, size: 22),
                    onPressed: () => Navigator.pop(context),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),

              const SizedBox(height: 12),

              const Text(
                'আপনার একাউন্টে ব্যবহৃত ১১ ডিজিটের মোবাইল নম্বরটি লিখুন:',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  height: 1.35,
                ),
              ),

              const SizedBox(height: 12),

              // Mobile Number Input Field
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                style: _dialogInputTextStyle,
                strutStyle: _dialogInputStrutStyle,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(11),
                ],
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '০১৭১১০০০০০০',
                  hintStyle: const TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 15.0,
                    color: AppColors.textMuted,
                    height: 1.25,
                  ),
                  prefixIcon: const Icon(Icons.phone_android_rounded, color: AppColors.primary, size: 22),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFCFD8DC)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFCFD8DC)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // Search Button
              SizedBox(
                height: 44,
                child: ElevatedButton.icon(
                  onPressed: _isSearching ? null : _searchGmailByPhone,
                  icon: _isSearching
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(Icons.search_rounded, color: Colors.white, size: 19),
                  label: Text(
                    _isSearching ? 'অনুসন্ধান চলছে...' : 'জিমেইল খুঁজুন',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 1,
                  ),
                ),
              ),

              // Error Box
              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFFCDD2)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: AppColors.alertCritical, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.alertCritical,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Found Email Result Box (Modern, Spacious & Encrypted Verification Badge)
              if (_foundFullEmail != null) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F8F1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFA5D6A7), width: 1.2),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0A000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32), size: 19),
                          SizedBox(width: 8),
                          Text(
                            'নিবন্ধিত জিমেইল পাওয়া গেছে:',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF1B5E20),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFC8E6C9)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.email_outlined, color: AppColors.primary, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _maskedEmail ?? '',
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1B5E20),
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                            const Icon(Icons.lock_rounded, color: Color(0xFF2E7D32), size: 18),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      // আধুনিক ও প্রফেশনাল ব্যাজ/ইনফো ট্যাগ
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFA5D6A7)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('🔒', style: TextStyle(fontSize: 12)),
                            SizedBox(width: 5),
                            Text(
                              'এনক্রিপ্টেড অ্যাকাউন্ট ভেরিফিকেশন',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1B5E20),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'আপনার নিবন্ধিত ইমেইলটি শনাক্ত করা হয়েছে। পাসওয়ার্ড পুনরুদ্ধারে এগিয়ে যান।',
                        style: TextStyle(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF2E7D32),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // অপশন ২: সরাসরি রিসেট ইমেইল পাঠানো অথবা ১ ঘণ্টার কুলডাউন ওয়ার্নিং
                if (_cooldownRemainingMinutes != null && _cooldownRemainingMinutes! > 0) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8E1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFFE082)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.timer_outlined, color: Color(0xFFF57C00), size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'আপনি সম্প্রতি পাসওয়ার্ড রিসেট লিঙ্ক পাঠিয়েছেন। নতুন রিকোয়েস্ট পাঠাতে আরো ${BanglaNumberConverter.toBangla(_cooldownRemainingMinutes.toString())} মিনিট অপেক্ষা করতে হবে।',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFFE65100),
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Container(
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2E7D32), Color(0xFF1B5E20)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF2E7D32).withOpacity(0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ElevatedButton.icon(
                      onPressed: _isSendingReset ? null : _sendPasswordResetEmail,
                      icon: _isSendingReset
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                      label: Text(
                        _isSendingReset ? 'লিঙ্ক পাঠানো হচ্ছে...' : 'পাসওয়ার্ড রিসেট মেইল পাঠান',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
