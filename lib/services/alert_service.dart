import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/alert_history_entry.dart';
import '../models/user_profile.dart';
import 'database_service.dart';
import 'location_service.dart';
import 'sms_service.dart';

class AlertResult {
  final bool success;
  final String disease;
  final String message;
  final int? statusCode;

  const AlertResult({
    required this.success,
    required this.disease,
    required this.message,
    this.statusCode,
  });
}

/// Outcome of one emergency alert across both channels.
class EmergencyAlertResult {
  final String disease;
  final DateTime timestamp;
  final String alertText;
  final String locationText;
  final String? mapsUrl;
  final AlertResult email;
  final SmsResult sms;

  const EmergencyAlertResult({
    required this.disease,
    required this.timestamp,
    required this.alertText,
    required this.locationText,
    required this.mapsUrl,
    required this.email,
    required this.sms,
  });

  bool get anySent => email.success || sms.success;
}

/// Where the patient is at the moment of the alert.
class _AlertLocation {
  final String address;
  final double? latitude;
  final double? longitude;
  const _AlertLocation(this.address, this.latitude, this.longitude);

  String? get mapsUrl => (latitude != null && longitude != null)
      ? LocationService.googleMapsUrl(latitude!, longitude!)
      : null;

  /// Address followed by the Google Maps link, as used in email and SMS.
  String get fullText =>
      mapsUrl == null ? address : '$address - Google Maps: $mapsUrl';
}

class AlertService {
  static const String apiUrl =
      'https://wellwisetesting-h2a7erara0b5bqbn.centralindia-01.azurewebsites.net/api/neuroguard/send';

  static String getDiseaseForButton(int buttonId) {
    if (buttonId == 1) {
      return 'Epilepsy Signal';
    } else {
      return 'Seizure signal';
    }
  }

  /// Uses a fresh GPS fix if one can be obtained quickly, otherwise falls back
  /// to the coordinates saved in the profile. The alert is never blocked on GPS
  /// for longer than a few seconds.
  static Future<_AlertLocation> _resolveLocation(UserProfile profile) async {
    try {
      final pos = await LocationService.getAccuratePosition(
        maxWait: const Duration(seconds: 6),
      );
      return _AlertLocation(
          profile.patientLocation.trim(), pos.latitude, pos.longitude);
    } catch (e) {
      debugPrint('Live GPS unavailable for alert, using saved location: $e');
      return _AlertLocation(
          profile.patientLocation.trim(), profile.latitude, profile.longitude);
    }
  }

  /// The single alert text shared by email (as the payload) and SMS.
  static String buildAlertText({
    required UserProfile profile,
    required String disease,
    required String locationText,
    required DateTime time,
  }) {
    final when = DateFormat('dd MMM yyyy, hh:mm:ss a').format(time);
    return 'NeuroGuard ALERT: $disease detected\n'
        'Time: $when\n'
        '\n'
        'PATIENT\n'
        'Name: ${profile.patientName.trim()}\n'
        'Age: ${profile.patientAge.trim()}\n'
        'Gender: ${profile.patientGender.trim()}\n'
        'Phone: ${profile.patientPhone.trim()}\n'
        'Location: $locationText';
  }

  /// Patient name plus age, gender and phone in one line. The email server
  /// template only prints `patientName`, so the details ride along in it.
  static String patientSummary(UserProfile profile) {
    return '${profile.patientName.trim()} '
        '(Age: ${profile.patientAge.trim()}, '
        'Gender: ${profile.patientGender.trim()}, '
        'Phone: ${profile.patientPhone.trim()})';
  }

  static Future<AlertResult> _sendEmail({
    required UserProfile profile,
    required String disease,
    required _AlertLocation location,
    required String alertText,
    required DateTime time,
  }) async {
    final payload = {
      'caretakerEmail': profile.caretakerEmail.trim(),
      'patientName': patientSummary(profile),
      // Individual fields, for when the email template is updated to use them.
      'patientNameOnly': profile.patientName.trim(),
      'patientAge': profile.patientAge.trim(),
      'patientGender': profile.patientGender.trim(),
      'patientPhone': profile.patientPhone.trim(),
      // The Maps link is part of the location string so it appears in the
      // email even if the server ignores the extra fields below.
      'location': location.fullText,
      'disease': disease,
      'latitude': location.latitude,
      'longitude': location.longitude,
      'mapsUrl': location.mapsUrl,
      'timestamp': time.toIso8601String(),
      'message': alertText,
    };

    debugPrint('Sending Alert to $apiUrl with payload: $payload');

    try {
      final response = await http
          .post(
            Uri.parse(apiUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      debugPrint('Alert response (${response.statusCode}): ${response.body}');

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return AlertResult(
          success: true,
          disease: disease,
          statusCode: response.statusCode,
          message: 'Email sent to ${profile.caretakerEmail}',
        );
      } else {
        return AlertResult(
          success: false,
          disease: disease,
          statusCode: response.statusCode,
          message: 'Email server error ${response.statusCode}',
        );
      }
    } catch (e) {
      debugPrint('Error sending alert: $e');
      return AlertResult(
        success: false,
        disease: disease,
        message: 'Email failed: ${e.toString()}',
      );
    }
  }

  /// Sends the alert by email and SMS at the same time with identical
  /// content, then records it in the alert history.
  static Future<EmergencyAlertResult> sendEmergencyAlert({
    required UserProfile profile,
    required String disease,
  }) async {
    final time = DateTime.now();
    final location = await _resolveLocation(profile);
    final alertText = buildAlertText(
      profile: profile,
      disease: disease,
      locationText: location.fullText,
      time: time,
    );

    final results = await Future.wait<Object>([
      _sendEmail(
        profile: profile,
        disease: disease,
        location: location,
        alertText: alertText,
        time: time,
      ),
      SmsService.send(to: profile.caretakerPhone, message: alertText),
    ]);
    final email = results[0] as AlertResult;
    final sms = results[1] as SmsResult;

    try {
      await DatabaseService.instance.insertAlertHistory(AlertHistoryEntry(
        timestamp: time,
        disease: disease,
        message: alertText,
        location: location.address,
        latitude: location.latitude,
        longitude: location.longitude,
        mapsUrl: location.mapsUrl,
        emailSent: email.success,
        emailStatus: email.message,
        smsSent: sms.success,
        smsStatus: sms.message,
      ));
    } catch (e) {
      debugPrint('Failed to save alert history: $e');
    }

    return EmergencyAlertResult(
      disease: disease,
      timestamp: time,
      alertText: alertText,
      locationText: location.fullText,
      mapsUrl: location.mapsUrl,
      email: email,
      sms: sms,
    );
  }

  /// Kept for existing callers: maps a button to its disease and sends.
  static Future<EmergencyAlertResult> sendAbnormalityAlert({
    required UserProfile profile,
    required int buttonId,
  }) {
    return sendEmergencyAlert(
      profile: profile,
      disease: getDiseaseForButton(buttonId),
    );
  }
}
