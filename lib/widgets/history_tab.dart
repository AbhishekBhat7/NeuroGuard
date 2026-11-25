import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/alert_history_entry.dart';
import '../services/database_service.dart';
import '../theme/app_colors.dart';

/// Lists every alert (seizure, epilepsy and other warnings) with the time it
/// happened and the exact message sent to the caretaker. Newest first.
class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key});

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  List<AlertHistoryEntry> _entries = [];
  bool _isLoading = true;

  final _dayFormat = DateFormat('EEEE, dd MMM yyyy');
  final _timeFormat = DateFormat('hh:mm:ss a');

  @override
  void initState() {
    super.initState();
    DatabaseService.instance.historyRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    DatabaseService.instance.historyRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final entries = await DatabaseService.instance.getAlertHistory();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _isLoading = false;
    });
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('All alert records will be permanently deleted.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok == true) await DatabaseService.instance.clearAlertHistory();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primaryBlue),
      );
    }

    if (_entries.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.history, size: 64, color: AppColors.inactive),
              SizedBox(height: 16),
              Text(
                'No alerts yet',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textNavy,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Seizure and warning alerts sent to the caretaker will appear here with their time.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    // Group entries under a header per day.
    final children = <Widget>[
      Row(
        children: [
          Text(
            '${_entries.length} alert${_entries.length == 1 ? '' : 's'}',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: _confirmClearAll,
            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
            label: const Text('Clear all'),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
          ),
        ],
      ),
    ];
    String? lastDay;
    for (final entry in _entries) {
      final day = _dayFormat.format(entry.timestamp);
      if (day != lastDay) {
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
          child: Text(
            day,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppColors.primaryBlue,
            ),
          ),
        ));
        lastDay = day;
      }
      children.add(_buildEntryCard(entry));
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: children,
      ),
    );
  }

  Widget _buildEntryCard(AlertHistoryEntry entry) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.error.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.warning_amber_rounded,
                      size: 20, color: AppColors.error),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    entry.disease.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.error,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                Row(
                  children: [
                    const Icon(Icons.access_time,
                        size: 14, color: AppColors.textSecondary),
                    const SizedBox(width: 4),
                    Text(
                      _timeFormat.format(entry.timestamp),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textNavy,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 20),
            SelectableText(
              entry.message,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textNavy,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _statusChip(Icons.email_outlined, 'Email', entry.emailSent,
                    entry.emailStatus),
                _statusChip(
                    Icons.sms_outlined, 'SMS', entry.smsSent, entry.smsStatus),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (entry.mapsUrl != null)
                  TextButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(entry.mapsUrl!),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('Open in Google Maps'),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: 'Copy message',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: entry.message));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Message copied'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: AppColors.textSecondary),
                  onPressed: entry.id == null
                      ? null
                      : () => DatabaseService.instance
                          .deleteAlertHistory(entry.id!),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip(IconData icon, String label, bool ok, String detail) {
    final color = ok ? AppColors.success : AppColors.error;
    return Tooltip(
      message: detail,
      triggerMode: TooltipTriggerMode.tap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(
              '$label ${ok ? 'sent' : 'failed'}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
