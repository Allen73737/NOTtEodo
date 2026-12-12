import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local_store.dart';
import 'sanctuary_supabase_service.dart';

/// One notice from the admin.
class Announcement {
  final String id;
  final String message;
  final DateTime createdAt;
  final bool active;
  final DateTime? clearedAt;

  const Announcement({required this.id, required this.message, required this.createdAt, this.active = true, this.clearedAt});

  /// A row of `public.announcements`: short notices live in `title`, longer ones keep
  /// the full text in `body_md`. A notice is live while active, started and not ended.
  factory Announcement.fromRow(Map<String, dynamic> r, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final title = (r['title'] as String? ?? '').trim();
    final body = (r['body_md'] as String? ?? '').trim();
    final startsAt = DateTime.tryParse(r['starts_at'] as String? ?? '')?.toLocal();
    final endsAt = DateTime.tryParse(r['ends_at'] as String? ?? '')?.toLocal();
    final live = (r['is_active'] as bool? ?? false) && (startsAt == null || !startsAt.isAfter(at)) && (endsAt == null || endsAt.isAfter(at));
    return Announcement(
      id: '${r['id']}',
      message: body.isNotEmpty ? body : title,
      createdAt: DateTime.tryParse(r['created_at'] as String? ?? '')?.toLocal() ?? at,
      active: live,
      clearedAt: live ? null : endsAt,
    );
  }
}

/// Admin announcements: the live banner every user sees, and the history admins keep.
///
/// Stored in `public.announcements` (everyone reads the active one, only admins write),
/// with realtime so open apps show a new banner at once.
class AnnouncementService {
  static final AnnouncementService _instance = AnnouncementService._();
  factory AnnouncementService() => _instance;
  AnnouncementService._();

  /// The banner to show now, if any.
  final ValueNotifier<Announcement?> current = ValueNotifier(null);

  RealtimeChannel? _channel;
  static const _dismissedKey = 'announcement_dismissed';

  /// Notices meant for the app (the web site has its own).
  static const _targets = ['app', 'both'];

  SupabaseClient? get _client => SanctuarySupabaseService().client;

  /// Loads the live banner and listens for changes. Safe to call more than once.
  Future<void> start() async {
    final client = _client;
    if (client == null) return;
    await refresh();
    _channel ??= client
        .channel('announcements-live')
        .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'announcements', callback: (_) => refresh())
        .subscribe();
  }

  Future<void> refresh() async {
    final client = _client;
    if (client == null) return;
    try {
      final rows = await client
          .from('announcements')
          .select()
          .eq('is_active', true)
          .inFilter('target', _targets)
          .order('created_at', ascending: false)
          .limit(10);
      final now = DateTime.now();
      final a = rows.map((r) => Announcement.fromRow(r, now: now)).where((a) => a.active && a.message.isNotEmpty).firstOrNull;
      current.value = (a == null || a.id == LocalStore().readString(_dismissedKey)) ? null : a;
    } catch (e) {
      debugPrint('announcements: $e');
    }
  }

  /// The person closed the banner; this one stays hidden on this phone.
  void dismiss() {
    final a = current.value;
    if (a == null) return;
    LocalStore().writeString(_dismissedKey, a.id);
    current.value = null;
  }

  /// Admin: publish [message] to everyone (empty clears the banner). Throws on failure.
  Future<void> publish(String message) async {
    final client = _client;
    if (client == null) throw StateError('Not connected to the server.');
    await client.rpc('publish_announcement', params: {'p_message': message.trim()});
    await refresh();
  }

  /// Admin: every announcement, newest first.
  Future<List<Announcement>> history({int limit = 100}) async {
    final client = _client;
    if (client == null) return const [];
    final rows = await client.from('announcements').select().inFilter('target', _targets).order('created_at', ascending: false).limit(limit);
    return [for (final r in rows) Announcement.fromRow(r)];
  }

  /// Admin: remove one from the history for good.
  Future<void> delete(String id) async {
    await _client?.from('announcements').delete().eq('id', id);
    await refresh();
  }
}

/// Shows the admin's live announcement as a banner at the top of the app.
class AnnouncementHost extends StatefulWidget {
  final Widget child;
  const AnnouncementHost({super.key, required this.child});

  @override
  State<AnnouncementHost> createState() => _AnnouncementHostState();
}

class _AnnouncementHostState extends State<AnnouncementHost> {
  Timer? _start;

  @override
  void initState() {
    super.initState();
    // Give sign-in a moment to connect first.
    _start = Timer(const Duration(seconds: 2), () => AnnouncementService().start());
  }

  @override
  void dispose() {
    _start?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        ValueListenableBuilder<Announcement?>(
          valueListenable: AnnouncementService().current,
          builder: (context, a, _) {
            if (a == null) return const SizedBox.shrink();
            final dark = Theme.of(context).brightness == Brightness.dark;
            final accent = dark ? const Color(0xFFD0485A) : const Color(0xFF8E2433);
            return Positioned(
              left: 12,
              right: 12,
              top: MediaQuery.paddingOf(context).top + 8,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Material(
                    color: dark ? const Color(0xFF141111) : const Color(0xFFFFF8EC),
                    elevation: 6,
                    shadowColor: Colors.black54,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: accent.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        children: [
                          Icon(LucideIcons.megaphone, size: 16, color: accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              a.message,
                              style: GoogleFonts.dmSans(fontSize: 13.5, height: 1.35, fontWeight: FontWeight.w600, color: dark ? Colors.white : Colors.black87),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Dismiss',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(Icons.close, size: 18, color: dark ? Colors.white70 : Colors.black54),
                            onPressed: AnnouncementService().dismiss,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
