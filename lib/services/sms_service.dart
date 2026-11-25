import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

class SmsResult {
  final bool success;
  final String message;
  const SmsResult({required this.success, required this.message});
}

/// Sends SMS from the phone's own SIM, i.e. from the patient's number.
///
/// * Android: sent automatically in the background through the native
///   SmsManager (see MainActivity.kt). Needs the SEND_SMS permission.
/// * iOS: Apple does not allow apps to send SMS silently, so the Messages
///   composer is opened pre-filled and the user has to tap Send.
class SmsService {
  static const MethodChannel _channel = MethodChannel('neuroguard/sms');

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Asks for SMS permission up front so it is not requested in the middle
  /// of an emergency. Returns true when automatic sending is possible.
  static Future<bool> ensurePermission() async {
    if (!_isAndroid) return false;
    var status = await Permission.sms.status;
    if (status.isGranted) return true;
    status = await Permission.sms.request();
    return status.isGranted;
  }

  static String _normalise(String phone) =>
      phone.replaceAll(RegExp(r'[^0-9+]'), '');

  static Future<SmsResult> send({
    required String to,
    required String message,
  }) async {
    final number = _normalise(to);
    if (number.isEmpty) {
      return const SmsResult(
          success: false, message: 'Caretaker phone number is empty');
    }

    if (_isAndroid) {
      if (!await ensurePermission()) {
        return const SmsResult(
            success: false, message: 'SMS permission not granted');
      }
      try {
        await _channel.invokeMethod<bool>('sendSms', {
          'phone': number,
          'message': message,
        });
        return SmsResult(success: true, message: 'SMS sent to $number');
      } on PlatformException catch (e) {
        debugPrint('SMS failed: ${e.code} ${e.message}');
        return SmsResult(
            success: false, message: 'SMS failed: ${e.message ?? e.code}');
      } catch (e) {
        return SmsResult(success: false, message: 'SMS failed: $e');
      }
    }

    // iOS / others: open the Messages composer pre-filled.
    // iOS expects "sms:<number>&body=<text>" with percent-encoded text.
    final uri =
        Uri.parse('sms:$number&body=${Uri.encodeComponent(message)}');
    try {
      final opened = await launchUrl(uri);
      return SmsResult(
        success: opened,
        message: opened
            ? 'SMS composer opened for $number (tap Send)'
            : 'Could not open SMS app',
      );
    } catch (e) {
      return SmsResult(success: false, message: 'Could not open SMS app: $e');
    }
  }
}
