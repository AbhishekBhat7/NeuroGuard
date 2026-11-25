/// One emergency alert (seizure / epilepsy / other warning) as it was sent,
/// stored locally so it can be shown in the History tab.
class AlertHistoryEntry {
  final int? id;
  final DateTime timestamp;
  final String disease;

  /// The exact alert text that was sent by email and SMS.
  final String message;
  final String location;
  final double? latitude;
  final double? longitude;
  final String? mapsUrl;
  final bool emailSent;
  final String emailStatus;
  final bool smsSent;
  final String smsStatus;

  const AlertHistoryEntry({
    this.id,
    required this.timestamp,
    required this.disease,
    required this.message,
    required this.location,
    this.latitude,
    this.longitude,
    this.mapsUrl,
    required this.emailSent,
    required this.emailStatus,
    required this.smsSent,
    required this.smsStatus,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'timestamp': timestamp.millisecondsSinceEpoch,
        'disease': disease,
        'message': message,
        'location': location,
        'latitude': latitude,
        'longitude': longitude,
        'mapsUrl': mapsUrl,
        'emailSent': emailSent ? 1 : 0,
        'emailStatus': emailStatus,
        'smsSent': smsSent ? 1 : 0,
        'smsStatus': smsStatus,
      };

  factory AlertHistoryEntry.fromMap(Map<String, dynamic> map) {
    return AlertHistoryEntry(
      id: map['id'] as int?,
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp'] as int),
      disease: map['disease'] as String? ?? '',
      message: map['message'] as String? ?? '',
      location: map['location'] as String? ?? '',
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      mapsUrl: map['mapsUrl'] as String?,
      emailSent: (map['emailSent'] as int? ?? 0) == 1,
      emailStatus: map['emailStatus'] as String? ?? '',
      smsSent: (map['smsSent'] as int? ?? 0) == 1,
      smsStatus: map['smsStatus'] as String? ?? '',
    );
  }
}
