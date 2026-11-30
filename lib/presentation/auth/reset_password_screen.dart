import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/widgets/global_popup.dart';

class ResetPasswordScreen extends StatefulWidget {
  final String uid;
  final String token;
  final String? initialEmail;

  const ResetPasswordScreen({
    super.key,
    required this.uid,
    required this.token,
    this.initialEmail,
  });

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _emailController = TextEditingController();
  final _newPassController = TextEditingController();
  final _confirmPassController = TextEditingController();
  final List<TextEditingController> _otpControllers = [];
  final List<FocusNode> _otpFocusNodes = [];
  int _boxCount = 8;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isLoading = false;
  bool _isCodeVerified = false;
  String _verifiedUid = '';
  String _verifiedResetCode = '';

  @override
  void initState() {
    super.initState();
    _initOtpBoxes(_boxCount);
    if (widget.initialEmail != null && widget.initialEmail!.isNotEmpty) {
      _emailController.text = widget.initialEmail!;
    }
    if (widget.uid.trim().isNotEmpty) {
      _verifiedUid = widget.uid.trim();
    }
    if (widget.token.trim().isNotEmpty && widget.uid.trim().isNotEmpty) {
      _isCodeVerified = true;
    }
  }

  void _initOtpBoxes(int count) {
    while (_otpControllers.length < count) {
      _otpControllers.add(TextEditingController());
      final node = FocusNode();
      node.addListener(() {
        if (mounted) setState(() {});
      });
      _otpFocusNodes.add(node);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _newPassController.dispose();
    _confirmPassController.dispose();
    for (final c in _otpControllers) {
      c.dispose();
    }
    for (final f in _otpFocusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  String get _enteredCode =>
      _otpControllers.take(_boxCount).map((c) => c.text.trim()).join();

  void _onOtpChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > 1) {
      if (digits.length > _boxCount) {
        setState(() {
          _boxCount = digits.length;
          _initOtpBoxes(_boxCount);
        });
      }
      for (int i = 0; i < digits.length && i < _boxCount; i++) {
        _otpControllers[i].text = digits[i];
      }
      final nextIdx = (digits.length - 1).clamp(0, _boxCount - 1);
      _otpFocusNodes[nextIdx].requestFocus();
      setState(() {});
      return;
    }

    _otpControllers[index].text = digits;
    if (digits.isNotEmpty && index < _boxCount - 1) {
      _otpFocusNodes[index + 1].requestFocus();
    }
    setState(() {});
  }

  Future<void> _verifyResetCode() async {
    final code = _enteredCode;
    if (code.length < 8) {
      await GlobalPopup.showError(
        context,
        title: 'ত্রুটি',
        message: 'সবগুলো ঘরে আপনার রিসেট কোডটি সঠিকভাবে বসান।',
      );
      return;
    }

    setState(() => _isLoading = true);
    GlobalPopup.showLoading(context, message: 'কোড যাচাই হচ্ছে...');

    try {
      final db = FirebaseFirestore.instance;
      String targetUid = _verifiedUid.isNotEmpty ? _verifiedUid : widget.uid.trim();

      if (targetUid.isEmpty) {
        final email = _emailController.text.trim();
        if (email.isEmpty) {
          GlobalPopup.hideLoading(context);
          setState(() => _isLoading = false);
          await GlobalPopup.showError(
            context,
            title: 'ত্রুটি',
            message: 'আপনার নিবন্ধিত ইমেইল ঠিকানা লিখুন।',
          );
          return;
        }
        final snap = await db
            .collection('users')
            .where('email', isEqualTo: email)
            .limit(1)
            .get();
        if (snap.docs.isEmpty) {
          GlobalPopup.hideLoading(context);
          setState(() => _isLoading = false);
          await GlobalPopup.showError(
            context,
            title: 'পাওয়া যায়নি',
            message: 'এই ইমেইলে কোনো অ্যাকাউন্ট পাওয়া যায়নি।',
          );
          return;
        }
        targetUid = snap.docs.first.id;
      }

      final doc = await db.collection('users').doc(targetUid).get();
      if (!doc.exists) {
        GlobalPopup.hideLoading(context);
        setState(() => _isLoading = false);
        await GlobalPopup.showError(
          context,
          title: 'ত্রুটি',
          message: 'ব্যবহারকারীর তথ্য পাওয়া যায়নি।',
        );
        return;
      }

      final data = doc.data() ?? {};
      final savedCode = (data['passwordResetCode'] ?? '').toString().trim();
      final isUsed = data['passwordResetUsed'] == true;
      final expiresAt = data['passwordResetExpiresAt'];

      bool isExpired = false;
      if (expiresAt is Timestamp) {
        isExpired = expiresAt.toDate().isBefore(DateTime.now());
      } else if (expiresAt is int) {
        isExpired = DateTime.now().millisecondsSinceEpoch > expiresAt;
      }

      if (isUsed) {
        GlobalPopup.hideLoading(context);
        setState(() => _isLoading = false);
        await GlobalPopup.showError(
          context,
          title: 'কোডটি ব্যবহৃত',
          message: 'এই রিসেট কোডটি ইতিমধ্যে ব্যবহার করা হয়েছে। নতুন কোডের জন্য আবার অনুরোধ করুন।',
        );
        return;
      }

      if (isExpired) {
        GlobalPopup.hideLoading(context);
        setState(() => _isLoading = false);
        await GlobalPopup.showError(
          context,
          title: 'মেয়াদ শেষ',
          message: 'রিসেট কোডের ৩০ মিনিটের মেয়াদ শেষ হয়ে গেছে। অনুগ্রহ করে আবার অনুরোধ করুন।',
        );
        return;
      }

      if (savedCode.isEmpty || savedCode != code) {
        GlobalPopup.hideLoading(context);
        setState(() => _isLoading = false);
        await GlobalPopup.showError(
          context,
          title: 'ভুল কোড',
          message: 'আপনার দেওয়া রিসেট কোডটি সঠিক নয়। অনুগ্রহ করে ইমেইল থেকে সঠিক কোডটি দিন।',
        );
        return;
      }

      if (!mounted) return;
      GlobalPopup.hideLoading(context);
      setState(() {
        _isLoading = false;
        _isCodeVerified = true;
        _verifiedUid = targetUid;
        _verifiedResetCode = code;
      });
    } catch (e) {
      if (mounted) {
        GlobalPopup.hideLoading(context);
        setState(() => _isLoading = false);
        await GlobalPopup.showError(
          context,
          title: 'ত্রুটি',
          message: 'কোড যাচাই করা যায়নি: $e',
        );
      }
    }
  }

  Future<void> _submitNewPassword() async {
    final newPass = _newPassController.text.trim();
    final confirmPass = _confirmPassController.text.trim();

    if (newPass.length < 6) {
      await GlobalPopup.showError(
        context,
        title: 'ত্রুটি',
        message: 'নতুন পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের হতে হবে।',
      );
      return;
    }
    if (newPass != confirmPass) {
      await GlobalPopup.showError(
        context,
        title: 'ত্রুটি',
        message: 'দুটি পাসওয়ার্ড এক নয়। অনুগ্রহ করে একই পাসওয়ার্ড দিন।',
      );
      return;
    }

    final targetUid = _verifiedUid.isNotEmpty ? _verifiedUid : widget.uid.trim();
    if (targetUid.isEmpty) return;

    setState(() => _isLoading = true);
    GlobalPopup.showLoading(context, message: 'পাসওয়ার্ড আপডেট হচ্ছে...');

    try {
      final docRef = FirebaseFirestore.instance.collection('users').doc(targetUid);
      await docRef.update({
        'password': newPass,
        'passwordResetUsed': true,
        'passwordResetCode': FieldValue.delete(),
        'passwordResetToken': FieldValue.delete(),
        'passwordResetExpiresAt': FieldValue.delete(),
        'lastPasswordReset': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      GlobalPopup.hideLoading(context);
      setState(() => _isLoading = false);

      await GlobalPopup.showSuccess(
        context,
        title: 'সফল!',
        message: 'আপনার নতুন পাসওয়ার্ড সফলভাবে সেভ হয়েছে। এখন নতুন পাসওয়ার্ড দিয়ে লগইন করুন।',
      );
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      if (mounted) {
        GlobalPopup.hideLoading(context);
        setState(() => _isLoading = false);
        await GlobalPopup.showError(
          context,
          title: 'ত্রুটি',
          message: 'পাসওয়ার্ড আপডেট করা যায়নি: $e',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsEmail = _verifiedUid.isEmpty && widget.uid.trim().isEmpty;

    return Scaffold(
      backgroundColor: const Color(0xFFF0FDF4),
      appBar: AppBar(
        title: const Text(
          'নতুন পাসওয়ার্ড সেট করুন',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: const Color(0xFF0F766E),
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _isCodeVerified
                          ? 'নতুন পাসওয়ার্ড সেট করুন'
                          : 'রিসেট কোড যাচাই করুন',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isCodeVerified
                          ? 'কোড যাচাই সম্পন্ন হয়েছে। নিচে আপনার নতুন পাসওয়ার্ড দিন।'
                          : 'ইমেইলে পাওয়া কোডটি নিচের ঘরগুলোতে বসান:',
                      style: const TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
                    ),
                    if (!_isCodeVerified) ...[
                      if (needsEmail) ...[
                        const SizedBox(height: 16),
                        TextField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            labelText: 'নিবন্ধিত ইমেইল ঠিকানা',
                            prefixIcon: const Icon(Icons.email_outlined, color: Color(0xFF0F766E)),
                            filled: true,
                            fillColor: const Color(0xFFF8FAFC),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 6,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: List.generate(_boxCount, (index) {
                          final hasFocus = _otpFocusNodes[index].hasFocus;
                          final hasText = _otpControllers[index].text.isNotEmpty;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutBack,
                            width: 36,
                            height: 46,
                            transform: Matrix4.identity()..scale(hasFocus || hasText ? 1.06 : 1.0),
                            decoration: BoxDecoration(
                              color: hasText ? const Color(0xFFECFDF5) : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: hasFocus
                                    ? const Color(0xFF0F766E)
                                    : hasText
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFFCBD5E1),
                                width: hasFocus || hasText ? 2 : 1.3,
                              ),
                            ),
                            child: KeyboardListener(
                              focusNode: FocusNode(),
                              onKeyEvent: (event) {
                                if (event is KeyDownEvent &&
                                    event.logicalKey == LogicalKeyboardKey.backspace &&
                                    _otpControllers[index].text.isEmpty &&
                                    index > 0) {
                                  _otpFocusNodes[index - 1].requestFocus();
                                }
                              },
                              child: TextField(
                                controller: _otpControllers[index],
                                focusNode: _otpFocusNodes[index],
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F766E),
                                ),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  counterText: '',
                                  contentPadding: EdgeInsets.zero,
                                ),
                                onChanged: (val) => _onOtpChanged(index, val),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: _isLoading ? null : _verifyResetCode,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'কোড যাচাই করুন',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 16),
                      TextField(
                        controller: _newPassController,
                        obscureText: _obscureNew,
                        decoration: InputDecoration(
                          labelText: 'নতুন পাসওয়ার্ড',
                          hintText: 'কমপক্ষে ৬ অক্ষর',
                          prefixIcon: const Icon(Icons.lock_outline, color: Color(0xFF0F766E)),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureNew ? Icons.visibility_off : Icons.visibility,
                              color: const Color(0xFF0F766E),
                            ),
                            onPressed: () => setState(() => _obscureNew = !_obscureNew),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFECFDF5),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFF10B981), width: 1.5),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFF0F766E), width: 2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _confirmPassController,
                        obscureText: _obscureConfirm,
                        decoration: InputDecoration(
                          labelText: 'পাসওয়ার্ড নিশ্চিত করুন',
                          hintText: 'আবার একই পাসওয়ার্ড দিন',
                          prefixIcon: const Icon(Icons.lock_reset, color: Color(0xFF0284C7)),
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureConfirm ? Icons.visibility_off : Icons.visibility,
                              color: const Color(0xFF0284C7),
                            ),
                            onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF0F9FF),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFF38BDF8), width: 1.5),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: Color(0xFF0284C7), width: 2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      ElevatedButton(
                        onPressed: _isLoading ? null : _submitNewPassword,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'নতুন পাসওয়ার্ড সেভ করুন',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
