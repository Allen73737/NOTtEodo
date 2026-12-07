import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/services/crash_alert_listener.dart';
import '../../../core/services/sanctuary_supabase_service.dart';
import '../../../core/utils/date_labels.dart';

/// One row of `crash_reports`, as the admin sees it.
class AdminCrashReport {
  final String id;
  final DateTime createdAt;
  final DateTime lastSeenAt;
  final int occurrences;
  final int userCount;
  final String kind;
  final String? errorType;
  final String? message;
  final String? stack;
  final String? source;
  final String? appVersion;
  final String? platform;
  final String? deviceInfo;
  final String? userNote;
  final String? userEmail;
  final String status;
  final String? adminNotes;

  const AdminCrashReport({
    required this.id,
    required this.createdAt,
    required this.lastSeenAt,
    required this.occurrences,
    required this.userCount,
    required this.kind,
    required this.status,
    this.errorType,
    this.message,
    this.stack,
    this.source,
    this.appVersion,
    this.platform,
    this.deviceInfo,
    this.userNote,
    this.userEmail,
    this.adminNotes,
  });

  factory AdminCrashReport.fromJson(Map<String, dynamic> j) => AdminCrashReport(
        id: j['id'] as String,
        createdAt: DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        lastSeenAt: DateTime.tryParse(j['last_seen_at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        occurrences: (j['occurrences'] as num?)?.toInt() ?? 1,
        userCount: (j['user_count'] as num?)?.toInt() ?? 1,
        kind: j['kind'] as String? ?? 'crash',
        status: j['status'] as String? ?? 'new',
        errorType: j['error_type'] as String?,
        message: j['message'] as String?,
        stack: j['stack'] as String?,
        source: j['source'] as String?,
        appVersion: j['app_version'] as String?,
        platform: j['platform'] as String?,
        deviceInfo: j['device_info'] as String?,
        userNote: j['user_note'] as String?,
        userEmail: j['user_email'] as String?,
        adminNotes: j['admin_notes'] as String?,
      );

  String get headline {
    final note = userNote?.trim() ?? '';
    if (kind == 'user_report' && note.isNotEmpty) return note.length > 80 ? '${note.substring(0, 80)}…' : note;
    return errorType ?? 'Unknown error';
  }

  /// Plain text for pasting into an issue or a chat.
  String get details => [
        'Report $id (${kind == 'user_report' ? 'user report' : 'crash'}, $status)',
        'Seen $occurrences× by $userCount ${userCount == 1 ? 'user' : 'users'}, last ${lastSeenAt.toIso8601String()}',
        'App ${appVersion ?? '?'} · ${platform ?? '?'} · ${deviceInfo ?? '?'} · via ${source ?? '?'}',
        if (userNote != null) 'User note: $userNote',
        if (userEmail != null) 'Reply to: $userEmail',
        if (errorType != null || message != null) '${errorType ?? 'Error'}: ${message ?? ''}',
        if (stack != null) '\n$stack',
      ].join('\n');
}

/// The admin's crash inbox: every crash and problem report, newest first, updated
/// live as reports arrive. Triage by status, keep notes, copy details, or delete.
class AdminCrashReportsTab extends StatefulWidget {
  final bool isDark;
  final Color cardBg;
  final Color borderColor;
  final Color primaryText;
  final Color subText;
  final Color accent;
  final Color successGreen;
  final Color alertRed;

  const AdminCrashReportsTab({
    super.key,
    required this.isDark,
    required this.cardBg,
    required this.borderColor,
    required this.primaryText,
    required this.subText,
    required this.accent,
    required this.successGreen,
    required this.alertRed,
  });

  /// Reports still marked new, for the tab label.
  static final ValueNotifier<int> newCount = ValueNotifier(0);

  /// Reads the newest reports; empty when offline or not an admin.
  static Future<List<AdminCrashReport>> fetch() async {
    final client = SanctuarySupabaseService().client;
    if (client == null || SanctuarySupabaseService().currentUser == null) return const [];
    final rows = await client.from('crash_reports').select().order('last_seen_at', ascending: false).limit(200);
    final reports = [for (final r in rows as List) AdminCrashReport.fromJson(Map<String, dynamic>.from(r as Map))];
    newCount.value = reports.where((r) => r.status == 'new').length;
    return reports;
  }

  @override
  State<AdminCrashReportsTab> createState() => _AdminCrashReportsTabState();
}

class _AdminCrashReportsTabState extends State<AdminCrashReportsTab> {
  static const _statuses = ['new', 'investigating', 'fixed', 'ignored'];
  List<AdminCrashReport> _reports = const [];
  bool _loading = true;
  String? _error;
  String _filter = 'open';
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    CrashAlertListener().revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    CrashAlertListener().revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final reports = await AdminCrashReportsTab.fetch();
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load crash reports. Check the connection and that this account is an admin.';
      });
    }
  }

  Future<void> _update(AdminCrashReport r, Map<String, dynamic> fields) async {
    try {
      await SanctuarySupabaseService().client!.from('crash_reports').update(fields).eq('id', r.id);
      HapticFeedback.selectionClick();
      await _load();
    } catch (_) {
      _snack('Could not save the change.');
    }
  }

  Future<void> _delete(AdminCrashReport r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this report?'),
        content: const Text('It is removed for good. If the crash happens again, a new report is filed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await SanctuarySupabaseService().client!.from('crash_reports').delete().eq('id', r.id);
      await _load();
    } catch (_) {
      _snack('Could not delete the report.');
    }
  }

  Future<void> _editNotes(AdminCrashReport r) async {
    final ctrl = TextEditingController(text: r.adminNotes ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Admin notes'),
        content: TextField(controller: ctrl, minLines: 3, maxLines: 8, maxLength: 5000, decoration: const InputDecoration(hintText: 'Cause, fix, release it ships in…')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null) await _update(r, {'admin_notes': saved.trim().isEmpty ? null : saved.trim()});
  }

  void _snack(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Color _statusColor(String status) => switch (status) {
        'new' => widget.alertRed,
        'investigating' => const Color(0xFFC98A2E),
        'fixed' => widget.successGreen,
        _ => widget.subText,
      };

  @override
  Widget build(BuildContext context) {
    final shown = _reports.where((r) => switch (_filter) {
          'open' => r.status == 'new' || r.status == 'investigating',
          'all' => true,
          _ => r.status == _filter,
        }).toList();
    final newCount = _reports.where((r) => r.status == 'new').length;
    final last24h = _reports.where((r) => DateTime.now().difference(r.lastSeenAt) < const Duration(hours: 24)).fold<int>(0, (s, r) => s + r.occurrences);
    final userReports = _reports.where((r) => r.kind == 'user_report' && r.status == 'new').length;

    return RefreshIndicator(
      color: widget.accent,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          Text('CRASHES & PROBLEM REPORTS', style: GoogleFonts.dmSans(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: widget.accent)),
          const SizedBox(height: 4),
          Text(
            CrashAlertListener().isListening
                ? 'Live: new crashes appear here and on your phone the moment they are filed.'
                : 'Pull to refresh. Live alerts start once the server confirms this account is an admin.',
            style: GoogleFonts.dmSans(fontSize: 13, color: widget.subText),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _stat('New', '$newCount', newCount > 0 ? widget.alertRed : widget.successGreen),
              const SizedBox(width: 10),
              _stat('Last 24 h', '$last24h', widget.primaryText),
              const SizedBox(width: 10),
              _stat('User reports', '$userReports', widget.accent),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in const ['open', 'new', 'investigating', 'fixed', 'ignored', 'all'])
                ChoiceChip(
                  label: Text('${f[0].toUpperCase()}${f.substring(1)}'),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            _empty(LucideIcons.cloudOff, _error!)
          else if (shown.isEmpty)
            _empty(LucideIcons.shieldCheck, _filter == 'open' ? 'No open crashes. All quiet.' : 'Nothing here.')
          else
            for (final r in shown) _card(r),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: widget.cardBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: widget.borderColor)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: GoogleFonts.bodoniModa(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
              Text(label, style: GoogleFonts.dmSans(fontSize: 12, color: widget.subText)),
            ],
          ),
        ),
      );

  Widget _empty(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            Icon(icon, size: 32, color: widget.subText),
            const SizedBox(height: 10),
            Text(text, textAlign: TextAlign.center, style: GoogleFonts.dmSans(fontSize: 13.5, color: widget.subText)),
          ],
        ),
      );

  Widget _card(AdminCrashReport r) {
    final open = _expanded.contains(r.id);
    final mono = GoogleFonts.jetBrainsMono(fontSize: 11, height: 1.4, color: widget.primaryText);
    final status = _statusColor(r.status);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: r.status == 'new' ? status.withValues(alpha: 0.6) : widget.borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => open ? _expanded.remove(r.id) : _expanded.add(r.id)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(r.kind == 'user_report' ? LucideIcons.messageSquareWarning : LucideIcons.bug, size: 16, color: status),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(r.headline, maxLines: open ? 4 : 1, overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(fontSize: 14.5, fontWeight: FontWeight.w700, color: widget.primaryText)),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: status.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                    child: Text(r.status.toUpperCase(), style: GoogleFonts.dmSans(fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: status)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                [
                  '${r.occurrences}× · ${r.userCount} ${r.userCount == 1 ? 'user' : 'users'}',
                  'last ${DateLabels.dateTime(r.lastSeenAt)}',
                  if (r.appVersion != null) 'v${r.appVersion}',
                  if (r.platform != null) r.platform!,
                ].join(' · '),
                style: GoogleFonts.dmSans(fontSize: 12, color: widget.subText),
              ),
              if (open) ...[
                const SizedBox(height: 12),
                if (r.userNote != null) _field('User says', r.userNote!),
                if (r.userEmail != null) _field('Reply to', r.userEmail!),
                if (r.message != null) _field(r.errorType ?? 'Message', r.message!),
                _field('Device', '${r.deviceInfo ?? '?'} · via ${r.source ?? '?'} · first ${DateLabels.dateTime(r.createdAt)}'),
                if (r.adminNotes != null) _field('Admin notes', r.adminNotes!),
                if (r.stack != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: widget.isDark ? Colors.black : const Color(0xFFF6F2EA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(r.stack!, style: mono),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in _statuses)
                      ChoiceChip(
                        label: Text('${s[0].toUpperCase()}${s.substring(1)}'),
                        selected: r.status == s,
                        onSelected: r.status == s ? null : (_) => _update(r, {'status': s}),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton.icon(onPressed: () => _editNotes(r), icon: const Icon(LucideIcons.notebookPen, size: 15), label: const Text('Notes')),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: r.details));
                        _snack('Details copied.');
                      },
                      icon: const Icon(LucideIcons.copy, size: 15),
                      label: const Text('Copy'),
                    ),
                    const Spacer(),
                    IconButton(tooltip: 'Delete', onPressed: () => _delete(r), icon: Icon(LucideIcons.trash2, size: 17, color: widget.alertRed)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: GoogleFonts.dmSans(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1, color: widget.subText)),
            const SizedBox(height: 2),
            SelectableText(value, style: GoogleFonts.dmSans(fontSize: 13, height: 1.4, color: widget.primaryText)),
          ],
        ),
      );
}
