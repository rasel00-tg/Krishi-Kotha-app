import 'dart:convert';
import 'package:http/http.dart' as http;

/// কাস্টম Gmail-Safe HTML পাসওয়ার্ড রিসেট ইমেইল সার্ভিস (EmailJS REST API)
class PasswordResetEmailService {
  PasswordResetEmailService._();

  /// Google Apps Script Web App URL & R2 Banner Config
  static const String appsScriptWebAppUrl =
      'https://script.google.com/macros/s/AKfycbwFf4fYW6ZD-N8cWtgFWLSjpE9TPd-uRCtFnfjwHK_uyNwNA60z325nwSFqzey5p8djTg/exec';

  static const Map<String, String> emailConfig = {
    'bannerImageUrl':
        'https://pub-660f3103c4924ba0a9526f4bbc8dd392.r2.dev/assets/images/Email%20template%20photo.jpg',
    'resetBaseUrl': 'krishikotha://reset-password',
  };

  static bool get isConfigured => appsScriptWebAppUrl.isNotEmpty;

  static String buildResetLink({
    required String uid,
    required String token,
  }) {
    final base = emailConfig['resetBaseUrl'] ?? 'https://krishi-kotha.web.app';
    return '$base/?action=reset_password&uid=${Uri.encodeComponent(uid)}&token=${Uri.encodeComponent(token)}';
  }

  /// Gmail-Safe Table-Based HTML ইমেইল টেমপ্লেট (Dark/Light Mode Safe)
  static String buildPasswordResetEmailHtml({
    required String userName,
    required String toEmail,
    required String resetLink,
  }) {
    final safeName = userName.trim().isNotEmpty ? userName.trim() : 'কৃষক ভাই';
    final bannerUrl = emailConfig['bannerImageUrl'] ?? '';

    return '''
<!DOCTYPE html>
<html lang="bn">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>আপনার পাসওয়ার্ড রিসেট করুন</title>
</head>
<body style="margin:0;padding:0;background-color:#F0FDF4;font-family:Arial,Helvetica,sans-serif;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#F0FDF4;padding:24px 12px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="max-width:560px;background-color:#FFFFFF;border-radius:20px;overflow:hidden;border:1px solid #D1FAE5;">
          <!-- Top Banner Image -->
          <tr>
            <td style="padding:0;margin:0;">
              <img src="$bannerUrl" alt="কৃষি কথা" style="display:block;width:100%;max-height:210px;object-fit:cover;border:0;" />
            </td>
          </tr>
          <!-- Brand Header Pill & Title -->
          <tr>
            <td style="padding:24px 24px 10px 24px;text-align:center;">
              <span style="display:inline-block;background-color:#ECFDF5;color:#0F766E;font-size:12px;font-weight:bold;padding:6px 14px;border-radius:20px;border:1px solid #A7F3D0;">
                কৃষি কথা • পাসওয়ার্ড রিসেট
              </span>
              <h1 style="margin:14px 0 0 0;font-size:22px;font-weight:bold;color:#0F766E;">আপনার পাসওয়ার্ড রিসেট করুন</h1>
            </td>
          </tr>
          <!-- Body -->
          <tr>
            <td style="padding:14px 24px 24px 24px;color:#1F2937;font-size:15px;line-height:1.65;">
              <p style="margin:0 0 10px 0;font-size:16px;font-weight:bold;color:#0F766E;">প্রিয় $safeName,</p>
              <p style="margin:0 0 16px 0;">
                আপনার <strong>"কৃষি কথা"</strong> একাউন্টের পাসওয়ার্ড পরিবর্তনের অনুরোধ পাওয়া গেছে। নতুন পাসওয়ার্ড সেট করতে নিচের বাটনে ক্লিক করুন:
              </p>
              <!-- Highlighted Account Box -->
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#ECFDF5;border:1px solid #A7F3D0;border-radius:12px;margin-bottom:20px;">
                <tr>
                  <td style="padding:12px 14px;font-size:13.5px;color:#065F46;">
                    <div><strong>নিবন্ধিত ইমেইল:</strong> $toEmail</div>
                    <div style="margin-top:4px;"><strong>লিংকের মেয়াদ:</strong> 30 মিনিট</div>
                  </td>
                </tr>
              </table>
              <!-- CTA Button -->
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0">
                <tr>
                  <td align="center" style="padding:6px 0 20px 0;">
                    <a href="$resetLink" target="_blank" style="display:inline-block;background-color:#0F766E;color:#FFFFFF;text-decoration:none;font-size:16px;font-weight:bold;padding:15px 32px;border-radius:12px;">
                      নতুন পাসওয়ার্ড সেট করুন
                    </a>
                  </td>
                </tr>
              </table>
              <!-- Fallback Short Link -->
              <p style="margin:0 0 16px 0;font-size:12px;color:#6B7280;word-break:break-all;">
                বাটন কাজ না করলে এই লিংকে ক্লিক করুন:<br/>
                <a href="$resetLink" target="_blank" style="color:#0F766E;">$resetLink</a>
              </p>
              <!-- Amber Security Warning -->
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background-color:#FFFBEB;border:1px solid #FDE68A;border-radius:12px;">
                <tr>
                  <td style="padding:12px 14px;font-size:12.5px;color:#92400E;line-height:1.5;">
                    আপনি যদি এই অনুরোধ না করে থাকেন, তবে ইমেইলটি উপেক্ষা করুন। নিরাপত্তার স্বার্থে প্রতি 1 ঘন্টায় সর্বোচ্চ 1 বার লিংক পাঠানো যায়।
                  </td>
                </tr>
              </table>
            </td>
          </tr>
          <!-- Footer -->
          <tr>
            <td style="background-color:#F8FAF9;padding:16px 24px;text-align:center;border-top:1px solid #E5E7EB;font-size:13px;color:#4B5563;font-weight:bold;">
              ধন্যবাদান্তে, কৃষি কথা টিম
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>
''';
  }

  /// Google Apps Script Web App-এ POST করে কাস্টম HTML ইমেইল প্রেরণ
  static Future<void> sendResetEmail({
    required String toEmail,
    required String userName,
    required String uid,
    required String token,
    String resetCode = '',
  }) async {
    final resetLink = buildResetLink(uid: uid, token: token);
    final payload = jsonEncode({
      'toEmail': toEmail,
      'userName': userName.isNotEmpty ? userName : 'কৃষক ভাই',
      'resetCode': resetCode,
      'resetLink': resetLink,
    });

    var res = await http
        .post(
          Uri.parse(appsScriptWebAppUrl),
          headers: {'Content-Type': 'text/plain; charset=utf-8'},
          body: payload,
        )
        .timeout(const Duration(seconds: 20));

    // Google Apps Script 302 redirect follow
    if (res.statusCode == 302 && res.headers['location'] != null) {
      res = await http
          .get(Uri.parse(res.headers['location']!))
          .timeout(const Duration(seconds: 15));
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Apps Script HTTP ${res.statusCode}: ${res.body}');
    }
  }
}

