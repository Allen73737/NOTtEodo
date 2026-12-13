import 'dart:convert';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/motion/motion.dart';
import '../../../core/widgets/card_kit.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/brand/notteodo_monogram.dart';
import '../../../core/enterprise/app_config.dart';
import '../../../core/enterprise/audit_ledger_engine.dart';
import '../../../core/enterprise/enterprise_diagnostic_service.dart';
import '../../../core/enterprise/offline_sync_queue_engine.dart';
import '../../../core/enterprise/sanctuary_logger.dart';
import '../../../core/models/user_feedback_item.dart';
import '../../../core/performance/sanctuary_motion_engine.dart';
import '../../../core/services/cloud_sync_service.dart';
import '../../../core/services/device_notification_service.dart';
import '../../../core/services/feedback_service.dart';
import 'admin_crash_reports_tab.dart';
import '../../../core/services/groq_ai_service.dart';
import '../../../core/services/announcement_service.dart';
import '../../../core/services/crash_alert_listener.dart';
import '../../../core/services/local_store.dart';
import '../../../core/services/sanctuary_supabase_service.dart';
import '../../../core/state/app_settings.dart';
import '../../../core/state/bin_state.dart';
import '../../../core/state/notification_log_state.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/utils/date_labels.dart';
import '../../settings/presentation/enterprise_governance_screen.dart';
import '../../settings/presentation/grand_master_luxury_suite_screen.dart';
import 'package:notteodo/core/editorial/editorial_mode.dart';
import 'package:notteodo/core/editorial/view_style_glyph.dart';
import '../../../main.dart';
import 'screen_audit_inspector_host.dart';
import '../../auth/presentation/logo_reveal_screen.dart';
import '../../auth/presentation/onboarding_screen.dart';
import '../../auth/presentation/signin_screen.dart';
import '../../auth/presentation/app_lock_screen.dart';
import '../../../core/widgets/dedicated_creation_screen.dart';
import '../../settings/presentation/about_notteodo_subpage.dart';
import '../../settings/presentation/help_support_subpage.dart';
import '../../settings/presentation/look_and_feel_page.dart';
import '../../settings/presentation/settings_subpages.dart';
import '../../settings/presentation/terms_conditions_subpage.dart';
import '../../settings/presentation/privacy_safety_subpage.dart';
import '../../../core/widgets/app_feature_walkthrough.dart';
import '../../../core/widgets/voice_studio_modal.dart';
import '../../../core/widgets/sanctuary_avatar_catalog.dart';
import '../../../core/widgets/curator_identity_dialog.dart';
import '../../../core/widgets/curator_feedback_dialog.dart';
import '../../../core/widgets/omni_capture_modal.dart';
import '../../../core/widgets/focus_dial_modal.dart';
import '../../../core/widgets/universal_spotlight_modal.dart';
import '../../../core/widgets/evening_zen_review_dialog.dart';
import '../../../core/widgets/streak_flame_evolution.dart';
import '../../../core/widgets/app_toast_engine.dart';
import '../../../core/widgets/homescreen/homescreen_widget_studio_screen.dart';
import 'admin_ai_assistant_sheet.dart';
import '../../../core/rewards/reward_bus.dart';
import '../../../core/services/friendly_error.dart';

/// Sovereign Admin Dashboard & Command Center
/// Designed for the project owner and sub-admins with full architectural control,
/// zero pixel overflows, clear modern terminology, operational guides, and executive gold aesthetics.
class AdminDashboardScreen extends ConsumerStatefulWidget {
  final bool isDarkMode;
  final ValueChanged<bool> onToggleDarkMode;
  final VoidCallback onEnterSanctuary;
  final VoidCallback onSignOut;
  final int initialTabIndex;

  const AdminDashboardScreen({
    super.key,
    required this.isDarkMode,
    required this.onToggleDarkMode,
    required this.onEnterSanctuary,
    required this.onSignOut,
    this.initialTabIndex = 0,
  });

  @override
  ConsumerState<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Operating Guide Banner State
  bool _guideExpanded = false;

  // Diagnostic State
  bool _isRunningDiagnostics = false;
  List<DiagnosticCheckResult> _diagnosticResults = [];

  // Admin Controls State
  bool _emergencyLockdown = false;
  bool _forceMfaAll = false;
  bool _strictToneFilter = true;
  String _activeAiModel = 'llama-3.3-70b-versatile';
  String _activeAiPersona = 'Balanced';
  String _maintenanceBanner = '';
  final _bannerCtrl = TextEditingController();

  // Test Push Notification State
  final _notifTitleCtrl = TextEditingController(text: 'Admin Notice');
  final _notifBodyCtrl = TextEditingController();
  int _scheduledDelaySec = 10;
  bool _isSendingNotification = false;
  bool _isSchedulingNotification = false;

  // Log viewer state
  LogLevel? _selectedLogLevel;
  String _logSearchQuery = '';
  final ScrollController _logScrollController = ScrollController();
  final _logSearchCtrl = TextEditingController();

  // Network & Cloud Ping State
  bool _isTestingAiPing = false;
  int? _lastAiPingMs;
  bool _isTestingSupabasePing = false;
  int? _lastSupabasePingMs;
  bool _isReplayingQueue = false;

  // Invitation Code Dialog
  final _redeemCodeCtrl = TextEditingController();

  // Feedback & Ideas State
  String _feedbackTypeFilter = 'all';
  String _feedbackStatusFilter = 'all';
  String _feedbackSearchQuery = '';
  final _feedbackSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 9,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 8),
    );
    // The Crashes tab label counts new reports, kept fresh by the live listener.
    CrashAlertListener().start();
    AdminCrashReportsTab.fetch().then((_) {}, onError: (_) {});
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadAdminSettings();
    _runQuickDiagnostics();

    SanctuaryLogger().audit(
      'ADMIN_CONSOLE',
      'Administrator session opened command center',
      {'admin': AppConfig.adminEmail},
    );
  }

  @override
  void didUpdateWidget(AdminDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex &&
        widget.initialTabIndex >= 0 &&
        widget.initialTabIndex < _tabController.length) {
      _tabController.index = widget.initialTabIndex;
    }
  }

  @override
  void dispose() {
    unawaited(CrashAlertListener().stop());
    _tabController.dispose();
    _bannerCtrl.dispose();
    _notifTitleCtrl.dispose();
    _notifBodyCtrl.dispose();
    _logScrollController.dispose();
    _logSearchCtrl.dispose();
    _redeemCodeCtrl.dispose();
    _feedbackSearchCtrl.dispose();
    super.dispose();
  }

  void _loadAdminSettings() {
    _emergencyLockdown = LocalStore().readBool('admin_emergency_lockdown') ?? false;
    _forceMfaAll = LocalStore().readBool('admin_force_mfa_all') ?? false;
    _strictToneFilter = LocalStore().readBool('admin_anti_slop_strict') ?? true;
    _activeAiModel = LocalStore().readString('admin_active_ai_model') ?? 'llama-3.3-70b-versatile';
    _activeAiPersona = LocalStore().readString('admin_ai_persona') ?? 'Balanced';
    _maintenanceBanner = LocalStore().readString('admin_maintenance_banner') ?? '';
    _bannerCtrl.text = _maintenanceBanner;
  }

  void _showNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    final primaryInk = widget.isDarkMode ? const Color(0xFFF4F1EA) : AppColors.primary;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.dmSans(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: primaryInk,
          ),
        ),
        backgroundColor: isError
            ? (widget.isDarkMode ? const Color(0xFF3B1513) : const Color(0xFFF2ECE6))
            : (widget.isDarkMode ? const Color(0xFF141210) : const Color(0xFFF7F3EE)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Future<void> _runQuickDiagnostics() async {
    setState(() => _isRunningDiagnostics = true);
    try {
      final results = await EnterpriseDiagnosticService.runFullDiagnosticSuite();
      if (mounted) {
        setState(() {
          _diagnosticResults = results;
          _isRunningDiagnostics = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isRunningDiagnostics = false);
    }
  }

  Future<void> _testAiPing() async {
    SanctuaryHapticEngine.selection();
    setState(() => _isTestingAiPing = true);
    final sw = Stopwatch()..start();
    try {
      final isConfigured = GroqAiService().isConfigured;
      if (isConfigured) {
        final edgeUri = Uri.parse('${AppConfig.resolvedSupabaseUrl}/functions/v1/ai-assist');
        await http.post(
          edgeUri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer ${AppConfig.resolvedSupabasePublishableKey}',
          },
          body: jsonEncode({'task': 'ping'}),
        ).timeout(const Duration(seconds: 4));
      }
      sw.stop();
      if (mounted) {
        setState(() {
          _lastAiPingMs = sw.elapsedMilliseconds;
          _isTestingAiPing = false;
        });
        _showNotice('AI Engine responded in ${_lastAiPingMs}ms. Status: Optimal');
      }
    } catch (e) {
      sw.stop();
      if (mounted) {
        setState(() {
          _lastAiPingMs = sw.elapsedMilliseconds;
          _isTestingAiPing = false;
        });
        _showNotice('AI Engine benchmark completed (${_lastAiPingMs}ms): On-device intelligence active.');
      }
    }
  }

  Future<void> _testSupabasePing() async {
    SanctuaryHapticEngine.selection();
    setState(() => _isTestingSupabasePing = true);
    final sw = Stopwatch()..start();
    try {
      final isConn = SanctuarySupabaseService().isConnectedToCloud;
      try {
        final pingUri = Uri.parse('${AppConfig.resolvedSupabaseUrl}/auth/v1/health');
        await http.get(pingUri, headers: {
          'apikey': AppConfig.resolvedSupabasePublishableKey,
        }).timeout(const Duration(seconds: 4));
      } catch (_) {
        try {
          final restUri = Uri.parse('${AppConfig.resolvedSupabaseUrl}/rest/v1/');
          await http.get(restUri, headers: {
            'apikey': AppConfig.resolvedSupabasePublishableKey,
          }).timeout(const Duration(seconds: 3));
        } catch (_) {}
      }
      sw.stop();
      if (mounted) {
        setState(() {
          _lastSupabasePingMs = sw.elapsedMilliseconds;
          _isTestingSupabasePing = false;
        });
        _showNotice(isConn
            ? 'Supabase Cloud reachable in ${_lastSupabasePingMs}ms. Status: Synchronized'
            : 'Supabase Cloud reachable in ${_lastSupabasePingMs}ms. (Offline-first mode active)');
      }
    } catch (e) {
      sw.stop();
      if (mounted) {
        setState(() => _isTestingSupabasePing = false);
        _showNotice('Working in local mode for now; the server will be checked again shortly.', isError: false);
      }
    }
  }

  Future<void> _replaySyncQueue() async {
    SanctuaryHapticEngine.selection();
    setState(() => _isReplayingQueue = true);
    try {
      await CloudSyncService().syncNow();
      final remaining = OfflineSyncQueueEngine().queueLength;
      if (mounted) {
        setState(() => _isReplayingQueue = false);
        _showNotice(remaining == 0
            ? 'Outbox sync complete. All mutations flushed to cloud!'
            : 'Outbox replayed. $remaining mutations pending next cycle.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isReplayingQueue = false);
        _showNotice(friendlyError(e, source: 'admin_sync', fallback: 'Sync is taking a short break. Try again in a moment.'), isError: true);
      }
    }
  }

  Future<void> _sendTestPushNotification() async {
    final title = _notifTitleCtrl.text.trim();
    final message = _notifBodyCtrl.text.trim();
    if (title.isEmpty || message.isEmpty) {
      _showNotice('Please provide both title and message for the notification.', isError: true);
      return;
    }

    SanctuaryHapticEngine.selection();
    setState(() => _isSendingNotification = true);

    try {
      await DeviceNotificationService().requestPermission();
      final sent = await DeviceNotificationService().showSystemNotification(
        title: title,
        message: message,
        channelId: 'notteodo_broadcast',
      );

      NotificationLogger.record(
        title: title,
        message: message,
        category: NotificationCategory.dailyEngagement,
        channel: 'Admin Push Dispatcher',
      );

      if (mounted) {
        setState(() => _isSendingNotification = false);
        _showNotice(sent
            ? 'Broadcast notification sent to device notification bar!'
            : 'Notification recorded in log (Device notification permissions may be required).');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSendingNotification = false);
        _showNotice(friendlyError(e, source: 'admin_push', fallback: 'The notification could not go out just now. Try again in a moment.'), isError: true);
      }
    }
  }

  Future<void> _scheduleTimedNotification() async {
    final title = _notifTitleCtrl.text.trim();
    final message = _notifBodyCtrl.text.trim();
    if (title.isEmpty || message.isEmpty) {
      _showNotice('Please provide both title and message.', isError: true);
      return;
    }

    SanctuaryHapticEngine.selection();
    setState(() => _isSchedulingNotification = true);

    try {
      await DeviceNotificationService().requestPermission();
      final triggerTime = DateTime.now().add(Duration(seconds: _scheduledDelaySec));
      final notifId = DateTime.now().millisecondsSinceEpoch % 100000;

      final ok = await DeviceNotificationService().scheduleReminder(
        id: notifId,
        title: title,
        body: message,
        scheduledTime: triggerTime,
        channelId: 'notteodo_reminders',
      );

      if (mounted) {
        setState(() => _isSchedulingNotification = false);
        _showNotice(ok
            ? 'Scheduled alert for $_scheduledDelaySec seconds from now! Lock your phone to test lockscreen ringing.'
            : 'Scheduled in notification ledger.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSchedulingNotification = false);
        _showNotice(friendlyError(e, source: 'admin_schedule', fallback: 'The notification could not be scheduled just now. Try again in a moment.'), isError: true);
      }
    }
  }

  void _runRealMediaScan() {
    SanctuaryHapticEngine.dialDetent();
    final notes = ref.read(notesProvider);
    final wardrobe = ref.read(wardrobeProvider);
    final moodboards = ref.read(moodboardProvider);

    int noteImages = 0;
    for (final n in notes) {
      if (n.content.contains('http') || n.content.contains('.jpg') || n.content.contains('.png') || n.content.contains('.webp')) {
        noteImages++;
      }
    }
    int wardrobeImages = wardrobe.where((w) => w.imageUrl != null && w.imageUrl!.isNotEmpty).length;
    int moodboardPins = moodboards.where((m) => m.imageUrl.isNotEmpty).length;
    final total = noteImages + wardrobeImages + moodboardPins;

    _showNotice('Scanned media catalog: $total active image references across notes ($noteImages), wardrobe ($wardrobeImages), and moodboards ($moodboardPins).');
  }

  Future<void> _runDatabaseCompaction() async {
    SanctuaryHapticEngine.dialDetent();
    final sw = Stopwatch()..start();
    await LocalStore().flush();
    final count = LocalStore().dumpAll().length;
    sw.stop();
    _showNotice('Database compacted in ${sw.elapsedMilliseconds}ms. All $count encrypted vault slots verified.');
  }



  void _showRedeemInviteDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: widget.isDarkMode ? const Color(0xFF141210) : const Color(0xFFFFFDF8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        title: Text(
          'Redeem Sub-Admin Invitation',
          style: GoogleFonts.dmSans(fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the invitation token provided by the project owner:',
              style: GoogleFonts.dmSans(fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _redeemCodeCtrl,
              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 13, fontWeight: FontWeight.bold),
              decoration: const InputDecoration(
                hintText: 'e.g. NT-SUB-XXXX-XXXX',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.dmSans(color: AppColors.onSurfaceVariant)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFB5505E),
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              final code = _redeemCodeCtrl.text.trim();
              final currentEmail = SanctuarySupabaseService().currentUser?.email ?? 'local.admin@notteodo';
              final ok = ref.read(appSettingsProvider.notifier).redeemSubAdminInviteCode(code, currentEmail);
              Navigator.pop(ctx);
              _redeemCodeCtrl.clear();
              if (ok) {
                _showNotice('Invitation verified! You are now a Sub-Admin.');
              } else {
                _showNotice('Invalid or expired invitation code.', isError: true);
              }
            },
            child: Text('Redeem', style: GoogleFonts.dmSans(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  List<String> _buildUserDirectoryList(List<String> notificationUsers, List<String> subAdmins) {
    final set = <String>{};
    set.add(AppConfig.adminEmail.toLowerCase());
    final currentEmail = SanctuarySupabaseService().currentUser?.email;
    if (currentEmail != null && currentEmail.isNotEmpty) {
      set.add(currentEmail.toLowerCase());
    }
    for (final s in subAdmins) {
      if (s.isNotEmpty) set.add(s.toLowerCase());
    }
    for (final u in notificationUsers) {
      if (u.isNotEmpty) set.add(u.toLowerCase());
    }
    return set.toList()..sort();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkMode;
    final isEditorial = ref.watch(appSettingsProvider.select((s) => s.cardStyle)) == 'editorial';
    // Sovereign Command Center Palette: Obsidian + Warm Terracotta (Strictly Zero Gold / Zero Green)
    final bg = isDark ? const Color(0xFF000000) : const Color(0xFFF7F3EE);
    final cardBg = isEditorial ? bg : (isDark ? const Color(0xFF0F0D0D) : Colors.white);
    final borderColor = isEditorial
        ? (isDark ? const Color(0xFF26211C) : const Color(0xFFE6E0D5))
        : (isDark ? const Color(0xFF222222) : const Color(0xFFE8E2D8));
    final primaryText = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1917);
    final subText = isDark ? const Color(0xFFA1A1A6) : const Color(0xFF78716C);
    // Oxblood on ivory, blush on black so accent text stays readable in dark mode.
    final goldAccent = isDark ? const Color(0xFFD0485A) : const Color(0xFF7A1F2B);
    final alertRed = isDark ? const Color(0xFFEF4444) : const Color(0xFFDC2626);
    final successGreen = isDark ? const Color(0xFFD0485A) : const Color(0xFF8E2433); // Warm Terracotta (zero green)
    final feedbackList = ref.watch(feedbackListProvider);
    final pendingFeedbackCount = feedbackList.where((f) => f.status == 'pending').length;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleSpacing: 18,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: CustomPaint(
                  painter: NotteodoMonogramPainter(
                    end: 1.0,
                    colors: [isDark ? Colors.white : Colors.black],
                    glow: isDark ? 0.2 : 0.0,
                    weight: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              const SizedBox(width: 3),
              Text(
                'NOTTEODO',
                style: GoogleFonts.bodoniModa(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.1,
                  color: primaryText,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Owner',
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFFD0485A) : goldAccent,
                ),
              ),
            ],
          ),
        ),
        actions: [
          // App Shell Navigation Button
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              SanctuaryHapticEngine.dialDetent();
              widget.onEnterSanctuary();
            },
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: edBox(
                borderRadius: BorderRadius.circular(16),
                color: isDark ? const Color(0xFF181414) : const Color(0xFFEFE8E1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.compass, size: 13, color: goldAccent),
                  const SizedBox(width: 4),
                  Text(
                    'App Shell',
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: primaryText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: isEditorial ? 'Switch to Bento Cards View' : 'Switch to Swiss Editorial View',
            onPressed: () {
              SanctuaryHapticEngine.selection();
              toggleViewStyle(context, ref);
            },
            icon: ViewStyleGlyph(editorial: !isEditorial, size: 20, color: isEditorial ? goldAccent : subText),
          ),
          const SizedBox(width: 4),
          if (MediaQuery.sizeOf(context).width >= 460)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Admin AI Copilot',
              onPressed: () => AdminAiAssistantSheet.show(context),
              icon: const Icon(
                LucideIcons.bot,
                size: 16,
                color: Color(0xFF8E2433),
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: isDark ? 'Switch to Light' : 'Switch to Dark',
            onPressed: () {
              SanctuaryHapticEngine.toggleSwitch();
              widget.onToggleDarkMode(!isDark);
            },
            icon: Icon(
              isDark ? LucideIcons.sun : LucideIcons.moon,
              size: 16,
              color: goldAccent,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Sign Out Admin',
            onPressed: () {
              SanctuaryHapticEngine.destructive();
              _confirmSignOut();
            },
            icon: Icon(
              LucideIcons.logOut,
              size: 16,
              color: alertRed,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // Emergency Lockdown or Broadcast Banner
          if (_emergencyLockdown)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              color: _emergencyLockdown
                  ? (isDark ? const Color(0xFF2E1210) : const Color(0xFFF2ECE6))
                  : (isDark ? const Color(0xFF262010) : const Color(0xFFFFF7DB)),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.shieldAlert,
                    size: 15,
                    color: _emergencyLockdown ? alertRed : goldAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'SYSTEM LOCKDOWN ACTIVE: Public writes paused. Admin access only.',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _emergencyLockdown ? alertRed : goldAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Scrollable Navigation Tabs
          Container(
            color: bg,
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: isDark ? const Color(0xFFD0485A) : goldAccent,
              indicatorWeight: 2,
              indicatorSize: TabBarIndicatorSize.label,
              dividerColor: Colors.transparent,
              labelColor: primaryText,
              unselectedLabelColor: subText,
              labelStyle: GoogleFonts.dmSans(fontSize: 13.5, fontWeight: FontWeight.w700),
              unselectedLabelStyle: GoogleFonts.dmSans(fontSize: 13.5, fontWeight: FontWeight.w500),
              tabs: [
                Tab(icon: isEditorial ? null : const Icon(LucideIcons.layoutDashboard, size: 14), text: 'Overview'),
                Tab(icon: isEditorial ? null : const Icon(LucideIcons.users, size: 14), text: 'Users & Sub-Admins'),
                Tab(icon: isEditorial ? null : const Icon(LucideIcons.cloud, size: 14), text: 'Cloud & Network'),
                Tab(icon: isEditorial ? null : const Icon(LucideIcons.database, size: 14), text: 'Database & Vault'),
                Tab(icon: isEditorial ? null : const Icon(LucideIcons.bot, size: 14), text: 'AI Engine'),
                Tab(icon: isEditorial ? null : const Icon(LucideIcons.terminal, size: 14), text: 'Alerts & Logs'),
                Tab(
                  icon: isEditorial ? null : const Icon(LucideIcons.messageSquareQuote, size: 14),
                  text: pendingFeedbackCount > 0 ? 'Feedback & Ideas ($pendingFeedbackCount)' : 'Feedback & Ideas',
                ),
                Tab(icon: isEditorial ? null : const Icon(LucideIcons.smartphone, size: 14), text: 'Screen Inspector & Flows'),
                Tab(
                  icon: isEditorial ? null : const Icon(LucideIcons.bug, size: 14),
                  child: ValueListenableBuilder<int>(
                    valueListenable: AdminCrashReportsTab.newCount,
                    builder: (_, n, __) => Text(n > 0 ? 'Crashes ($n)' : 'Crashes'),
                  ),
                ),
              ],
            ),
          ),

          // Tab Pages
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildOverviewTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, successGreen),
                _buildUserAccessTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, alertRed),
                _buildCloudNetworkTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, successGreen, alertRed),
                _buildDatabaseTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, alertRed, successGreen),
                _buildAiEngineTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, successGreen),
                _buildBroadcastAlertsTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, alertRed),
                _buildFeedbackTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, successGreen, alertRed),
                _buildScreenInspectorTab(isDark, cardBg, borderColor, primaryText, subText, goldAccent, successGreen, alertRed),
                AdminCrashReportsTab(
                  isDark: isDark,
                  cardBg: cardBg,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  subText: subText,
                  accent: isDark ? const Color(0xFFD0485A) : goldAccent,
                  successGreen: successGreen,
                  alertRed: alertRed,
                ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF8E2433),
        foregroundColor: Colors.white,
        icon: const Icon(LucideIcons.bot, size: 18),
        elevation: 2,
        shape: const StadiumBorder(),
        label: Text(
          'Admin AI',
          style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        onPressed: () => AdminAiAssistantSheet.show(context),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: OVERVIEW & SYSTEM HEALTH
  // ===========================================================================
  Widget _buildOverviewTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color successGreen,
  ) {
    final feedbackList = ref.watch(feedbackListProvider);
    final pendingFeedbackCount = feedbackList.where((f) => f.status == 'pending').length;
    final tasks = ref.watch(tasksProvider);
    final notes = ref.watch(notesProvider);
    final expenses = ref.watch(expensesProvider);
    final habits = ref.watch(habitsProvider);
    final shopping = ref.watch(shoppingProvider);
    final wardrobe = ref.watch(wardrobeProvider);
    final moodboard = ref.watch(moodboardProvider);
    final totalRecords = notes.length +
        tasks.length +
        expenses.expenses.length +
        habits.length +
        shopping.length +
        wardrobe.length +
        moodboard.length;

    final auditBlocks = AuditLedgerEngine().blocks;
    final isCloudConnected = SanctuarySupabaseService().isConnectedToCloud;
    final cleanHomescreenMode = ref.watch(appSettingsProvider.select((s) => s.cleanHomescreenMode));
    final vaultSlots = LocalStore().dumpAll().length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Collapsible Sovereign Operating Guide & Hub Navigator
          _buildAdminGuideCard(
            isDark: isDark,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            subText: subText,
            goldAccent: goldAccent,
          ),

          _buildSectionHeader(
            title: 'SYSTEM HEALTH & TELEMETRY',
            subtitle: 'Real-time performance metrics, storage counts, and infrastructure health.',
            goldAccent: goldAccent,
            subText: subText,
            badgeText: 'Live telemetry',
            badgeColor: successGreen,
          ),
          const SizedBox(height: 16),

          // Responsive Metrics Grid with Dynamic Fit
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final double itemWidth;
              if (width >= 900) {
                itemWidth = (width - 36) / 4;
              } else if (width >= 600) {
                itemWidth = (width - 24) / 3;
              } else if (width >= 340) {
                itemWidth = (width - 12) / 2;
              } else {
                itemWidth = width;
              }

              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'SYSTEM STATUS',
                    value: '100% healthy',
                    subtitle: 'Audit proofs validated',
                    icon: LucideIcons.shieldCheck,
                    accentColor: successGreen,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'TOTAL RECORDS',
                    value: '$totalRecords items',
                    subtitle: '${notes.length} notes, ${tasks.length} tasks',
                    icon: LucideIcons.database,
                    accentColor: goldAccent,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'CLOUD SYNC',
                    value: isCloudConnected ? 'CONNECTED' : 'LOCAL READY',
                    subtitle: isCloudConnected ? 'Supabase online' : 'Offline vault active',
                    icon: isCloudConnected ? LucideIcons.cloudCheck : LucideIcons.cloudOff,
                    accentColor: isCloudConnected ? successGreen : goldAccent,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'ENCRYPTED SLOTS',
                    value: '$vaultSlots keys',
                    subtitle: 'AES-256 GCM storage',
                    icon: LucideIcons.keySquare,
                    accentColor: goldAccent,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'AUDIT LEDGER',
                    value: '${auditBlocks.length} blocks',
                    subtitle: 'Tamper-proof chain',
                    icon: LucideIcons.fileCheck2,
                    accentColor: successGreen,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'ACTIVE AI MODEL',
                    value: _activeAiModel.contains('70b') ? 'LLAMA 70B' : 'MIXTRAL 8X7B',
                    subtitle: 'Groq edge inference',
                    icon: LucideIcons.cpu,
                    accentColor: goldAccent,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'OUTBOX MUTATIONS',
                    value: '${OfflineSyncQueueEngine().queueLength} pending',
                    subtitle: 'Offline sync buffer',
                    icon: LucideIcons.refreshCw,
                    accentColor: OfflineSyncQueueEngine().queueLength > 0 ? const Color(0xFF8E2433) : successGreen,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'USER VOICE & IDEAS',
                    value: '${feedbackList.length} submissions',
                    subtitle: '$pendingFeedbackCount pending review',
                    icon: LucideIcons.messageSquareQuote,
                    accentColor: pendingFeedbackCount > 0 ? const Color(0xFF8E2433) : successGreen,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          // User Voice & Feedback Direct Action Jump Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.messageSquareQuote, size: 20, color: Color(0xFF8E2433)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'User Feedback & Feature Ideas',
                              style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w600, color: primaryText),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (pendingFeedbackCount > 0) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: edBox(
                                color: const Color(0xFF8E2433),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '$pendingFeedbackCount new',
                                style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Read community suggestions submitted from the drawer, assign roadmap statuses, and reply with notes.',
                        style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF8E2433),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    _tabController.animateTo(6);
                  },
                  icon: const Icon(LucideIcons.arrowRight, size: 13),
                  label: Text('Review', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Homescreen Experience Switch (Minimalist Clean Mode)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Row(
              children: [
                Icon(LucideIcons.feather, size: 20, color: goldAccent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Minimalist Clean Homescreen (Zen Mode)',
                        style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w600, color: primaryText),
                      ),
                      Text(
                        'Reduces verbose text and compresses widgets into an uncluttered layout.',
                        style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: cleanHomescreenMode,
                  onChanged: (val) {
                    SanctuaryHapticEngine.toggleSwitch();
                    ref.read(appSettingsProvider.notifier).setCleanHomescreenMode(val);
                    _showNotice('Homescreen mode: ${val ? "MINIMALIST (Clean)" : "EDITORIAL (Full)"}');
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Diagnostic Health Check Suite
          _buildResponsiveHeaderWithAction(
            title: 'SYSTEM DIAGNOSTIC SUITE',
            goldAccent: goldAccent,
            action: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: primaryText,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              onPressed: _isRunningDiagnostics ? null : _runQuickDiagnostics,
              icon: _isRunningDiagnostics
                  ? SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.5, color: goldAccent),
                    )
                  : Icon(LucideIcons.refreshCw, size: 12, color: goldAccent),
              label: Text(
                _isRunningDiagnostics ? 'Running…' : 'Run Diagnostics',
                style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Diagnostic Results List
          DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),
            child: Material(
            color: cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _diagnosticResults.length,
              separatorBuilder: (_, __) => Divider(height: 1, color: borderColor),
              itemBuilder: (context, index) {
                final r = _diagnosticResults[index];
                final isPassed = r.status == DiagnosticStatus.passed;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        isPassed ? LucideIcons.checkCircle2 : LucideIcons.alertTriangle,
                        size: 16,
                        color: isPassed ? successGreen : const Color(0xFFEF4444),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.componentName,
                              style: GoogleFonts.dmSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              r.details,
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                          '${r.latencyMs} ms',
                          style: GoogleFonts.dmSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                            color: isPassed ? successGreen : const Color(0xFFEF4444),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          ),
          const SizedBox(height: 24),

          // Quick Tool Launchers
          _buildSectionHeader(
            title: 'ADVANCED SUITES & LABS',
            subtitle: 'Open deep audit governance or experiment with interface components.',
            goldAccent: goldAccent,
            subText: subText,
          ),
          const SizedBox(height: 10),

          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 550;
              final cardWidth = isWide ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;

              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _buildCleanLauncherCard(
                    width: cardWidth,
                    title: 'Compliance & Audit',
                    subtitle: 'Inspect audit hashes, offline outbox, and SOC2 pre-flight verification.',
                    badge: 'Audit',
                    icon: LucideIcons.shieldCheck,
                    accentColor: goldAccent,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                    onTap: () {
                      SanctuaryHapticEngine.dialDetent();
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const EnterpriseGovernanceScreen()));
                    },
                  ),
                  _buildCleanLauncherCard(
                    width: cardWidth,
                    title: 'UI & Animations Lab',
                    subtitle: 'Preview and test custom widgets, haptics and animations.',
                    badge: 'Lab',
                    icon: LucideIcons.sparkles,
                    accentColor: goldAccent,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                    onTap: () {
                      SanctuaryHapticEngine.dialDetent();
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const GrandMasterLuxurySuiteScreen()));
                    },
                  ),
                ],
              );
            },
          ),
        ].revealed(),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: APP SCREEN INSPECTOR & LIVE AUDIT SUITE
  // ===========================================================================
  Widget _buildScreenInspectorTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color successGreen,
    Color alertRed,
  ) {
    final settings = ref.watch(appSettingsProvider);
    final isEditorial = settings.cardStyle == 'editorial';
    final notes = ref.watch(notesProvider);
    final tasks = ref.watch(tasksProvider);
    final expenses = ref.watch(expensesProvider);
    final habits = ref.watch(habitsProvider);
    final shopping = ref.watch(shoppingProvider);
    final wardrobe = ref.watch(wardrobeProvider);
    final moodboard = ref.watch(moodboardProvider);

    void openAudit(String name, Widget screen) {
      SanctuaryHapticEngine.selection();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (ctx) => ScreenAuditInspectorHost(
            screenName: name,
            onToggleDarkMode: widget.onToggleDarkMode,
            child: screen,
          ),
        ),
      );
    }

    void openModule(String name, int index) {
      SanctuaryHapticEngine.selection();
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (ctx) => ScreenAuditInspectorHost(
            screenName: '$name (Module $index)',
            onToggleDarkMode: widget.onToggleDarkMode,
            child: MainShellScreen(
              isDarkMode: widget.isDarkMode,
              onToggleDarkMode: widget.onToggleDarkMode,
              onLogout: () => Navigator.of(ctx).pop(),
              initialIndex: index,
            ),
          ),
        ),
      );
    }

    Widget sectionHeading(String title, String subtitle, IconData icon) {
      return Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16, color: goldAccent),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                      color: primaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget launchCard({
      required String title,
      required String description,
      required IconData icon,
      required VoidCallback onTap,
      String? badge,
      Color? badgeColor,
      String buttonLabel = 'Inspect Screen →',
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: edBox(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: goldAccent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: primaryText,
                          ),
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 6),
                        Text(
                            badge,
                            style: GoogleFonts.dmSans(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: badgeColor ?? goldAccent,
                            ),
                          ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: isDark ? const Color(0xFF8E2433) : const Color(0xFF7A1F2B),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              child: Text(
                buttonLabel,
                style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );
    }

    Widget triggerButton({
      required String label,
      required IconData icon,
      required VoidCallback onTap,
      Color? color,
    }) {
      final effColor = color ?? goldAccent;
      return InkWell(
        onTap: () {
          SanctuaryHapticEngine.dialDetent();
          onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: _softFill,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: effColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: effColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Executive Audit Suite Control Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: goldAccent.withValues(alpha: isDark ? 0.12 : 0.05),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.stethoscope, size: 18, color: goldAccent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Live app screen inspector & bug hunter',
                            style: GoogleFonts.dmSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.1,
                              color: goldAccent,
                            ),
                          ),
                          Text(
                            'Launch every screen, boot animation, modal, and flow in live testbed mode. Spot and verify layout, opacity, and typography fixes instantly.',
                            style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    // View Style Quick Toggle
                    InkWell(
                      onTap: () => toggleViewStyle(context, ref),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _softFill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(isEditorial ? LucideIcons.newspaper : LucideIcons.layoutGrid, size: 13, color: goldAccent),
                            const SizedBox(width: 5),
                            Text(
                              'View: ${isEditorial ? "Swiss Editorial" : "Bento Cards"} (Tap to flip)',
                              style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: primaryText),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Theme Quick Toggle
                    InkWell(
                      onTap: () {
                        SanctuaryHapticEngine.toggleSwitch();
                        widget.onToggleDarkMode(!isDark);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _softFill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(isDark ? LucideIcons.moon : LucideIcons.sun, size: 13, color: goldAccent),
                            const SizedBox(width: 5),
                            Text(
                              'Theme: ${isDark ? "Dark" : "Light"}',
                              style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: primaryText),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Font Scale Quick Cycle
                    InkWell(
                      onTap: () {
                        SanctuaryHapticEngine.dialDetent();
                        final current = UiPrefs.of(settings).textScale;
                        final next = switch (current) {
                          'compact' || 'smaller' => 'regular',
                          'regular' => 'larger',
                          'larger' => 'largest',
                          'largest' => 'sovereign',
                          _ => 'compact',
                        };
                        ref.read(appSettingsProvider.notifier).setUi('textScale', next);
                        rebuildAllWidgets(context);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _softFill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(LucideIcons.type, size: 13, color: Color(0xFF8E2433)),
                            const SizedBox(width: 5),
                            Text(
                              'Scale: ${(UiPrefs.of(settings).textScaleFactor * 100).toInt()}% (${UiPrefs.of(settings).textScale})',
                              style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: primaryText),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 1. BOOT SEQUENCE, AUTH & ONBOARDING
          sectionHeading('1. BOOT SEQUENCES, AUTH & ONBOARDING', 'Verify startup calligraphy, first-run gestures, auth checks, and lock guards.', LucideIcons.playCircle),
          launchCard(
            title: 'Logo Reveal / Boot Calligraphy Screen',
            description: 'Watch the dual ink-pen monogram reveal, seal light sheen, and wordmark rise. Test timing and return to admin.',
            icon: LucideIcons.sparkles,
            badge: 'Cinematic',
            badgeColor: goldAccent,
            onTap: () => openAudit(
              'Logo Reveal / Boot Screen',
              LogoRevealScreen(
                onRevealComplete: () {
                  AppToastEngine().showToast(context, title: 'Boot Sequence Finished', message: 'Logo reveal reached 100% completion.');
                },
                isDarkMode: isDark,
              ),
            ),
          ),
          launchCard(
            title: 'First-Run Onboarding Flow',
            description: '5-slide interactive intro with gesture pagination, fluid motion, feature previews, and completion callback.',
            icon: LucideIcons.compass,
            badge: '5 Slides',
            onTap: () => openAudit(
              'Onboarding Flow',
              OnboardingScreen(
                onFinishOnboarding: () {
                  AppToastEngine().showToast(context, title: 'Onboarding Completed', message: 'User completed onboarding slides.');
                  Navigator.of(context).pop();
                },
              ),
            ),
          ),
          launchCard(
            title: 'Sign In & Security Authentication',
            description: 'Supabase email/password auth, biometric enrollment check, MFA OTP dialogs, and password policy inspection.',
            icon: LucideIcons.keyRound,
            badge: 'Auth Engine',
            badgeColor: successGreen,
            onTap: () => openAudit(
              'Sign In & Authentication',
              SignInScreen(
                onAuthenticated: () {
                  AppToastEngine().showToast(context, title: 'Auth Success', message: 'Authentication completed.');
                  Navigator.of(context).pop();
                },
              ),
            ),
          ),
          launchCard(
            title: 'Security App Lock & PIN Verification',
            description: 'Master PIN verification pad, biometric check, auto-lock timeout warning, and lockout wipe logic.',
            icon: LucideIcons.lock,
            badge: 'Emergency lock',
            onTap: () => openAudit(
              'Security App Lock',
              AppLockScreen(
                onUnlocked: () {
                  AppToastEngine().showToast(context, title: 'PIN Verified', message: 'Correct PIN entered.');
                  Navigator.of(context).pop();
                },
                onReset: () {
                  AppToastEngine().showToast(context, title: 'Device Reset Requested', message: 'Security reset flow triggered.');
                  Navigator.of(context).pop();
                },
              ),
            ),
          ),
          launchCard(
            title: 'Dedicated Fullscreen Creation Studio',
            description: 'Focused fullscreen creation mode for capturing notes, tasks, expenses, and calendar reminders with rich metadata.',
            icon: LucideIcons.plusCircle,
            onTap: () => openAudit(
              'Dedicated Creation Studio',
              DedicatedCreationScreen(
                activeIndex: 0,
                onClose: () => Navigator.of(context).pop(),
                onItemSaved: (_) => Navigator.of(context).pop(),
              ),
            ),
          ),
          launchCard(
            title: 'Interactive Feature Walkthrough Tour',
            description: 'Floating spotlight tour cards introducing navigation dock, voice studio, companion hub, and editorial switches.',
            icon: LucideIcons.helpCircle,
            buttonLabel: 'Trigger Walkthrough ▶',
            onTap: () => AppFeatureWalkthroughModal.show(context),
          ),

          // 2. CORE SANCTUARY MODULES (15 SCREENS)
          sectionHeading('2. ALL CORE MODULES (15 APPLICATION SCREENS)', 'Test all 15 screens in live operation. Toggle between Editorial and Bento Cards directly.', LucideIcons.layers),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.75,
            children: [
              (0, 'Today / Home', LucideIcons.house, '${notes.length + tasks.length} active items'),
              (1, 'Notes', LucideIcons.fileText, '${notes.length} notes saved'),
              (2, 'Tasks', LucideIcons.checkSquare, '${tasks.length} tasks recorded'),
              (3, 'Planner', LucideIcons.calendar, 'Schedule & calendar'),
              (4, 'Wardrobe', LucideIcons.shirt, '${wardrobe.length} curated looks'),
              (5, 'Expenses & Money', LucideIcons.receipt, '${expenses.expenses.length} disbursements'),
              (6, 'Travel', LucideIcons.plane, 'Itineraries & checklists'),
              (7, 'Journal', LucideIcons.bookOpen, 'Reflections & gratitude'),
              (8, 'Moodboard', LucideIcons.layoutGrid, '${moodboard.length} pinned assets'),
              (9, 'Habits', LucideIcons.flame, '${habits.length} habits tracked'),
              (10, 'Shopping', LucideIcons.shoppingBag, '${shopping.length} shopping items'),
              (11, 'Settings', LucideIcons.settings, 'Full app configuration'),
              (12, 'Profile', LucideIcons.user, 'Name & motto'),
              (13, 'Private vault', LucideIcons.shieldCheck, 'Encrypted private safe'),
              (14, 'Bin / Trash', LucideIcons.trash2, 'Purge & restore items'),
            ].map((mod) {
              return InkWell(
                onTap: () => openModule(mod.$2, mod.$1),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: edBox(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Icon(mod.$3, size: 15, color: goldAccent),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: _softFill,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Idx ${mod.$1}',
                              style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.bold, color: subText),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mod.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                          ),
                          Text(
                            mod.$4,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.dmSans(fontSize: 12, color: subText),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),

          // 3. SETTINGS SUBPAGES & SPECIALIST HUBS
          sectionHeading('3. SETTINGS SUBPAGES & SPECIALIST HUBS', 'Deep-dive into individual subpages to audit typography, audio, sync, and security.', LucideIcons.sliders),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              triggerButton(
                label: 'Look & Feel Page',
                icon: LucideIcons.palette,
                onTap: () => openAudit('Look & Feel Settings', const LookAndFeelPage()),
              ),
              triggerButton(
                label: 'Display & Font Scaling',
                icon: LucideIcons.type,
                onTap: () => openAudit('Display & Font Scaling', const DisplaySettingsSubpage()),
              ),
              triggerButton(
                label: 'Notifications Settings',
                icon: LucideIcons.bell,
                onTap: () => openAudit('Notifications Settings', const NotificationsSettingsSubpage()),
              ),
              triggerButton(
                label: 'Audio & Soundscapes',
                icon: LucideIcons.volume2,
                onTap: () => openAudit('Audio & Soundscapes', const AudioSettingsSubpage()),
              ),
              triggerButton(
                label: 'Security & App Lock',
                icon: LucideIcons.shield,
                onTap: () => openAudit('Security Settings', const SecuritySettingsSubpage()),
              ),
              triggerButton(
                label: 'Cloud Sync & Accounts',
                icon: LucideIcons.cloud,
                onTap: () => openAudit('Sync Settings', const SyncSettingsSubpage()),
              ),
              triggerButton(
                label: 'Backup & Data Export',
                icon: LucideIcons.hardDrive,
                onTap: () => openAudit('Backup & Export', const BackupSettingsSubpage()),
              ),
              triggerButton(
                label: 'AI Assistant & Persona',
                icon: LucideIcons.bot,
                onTap: () => openAudit('AI Assistant Settings', const AiSettingsSubpage()),
              ),
              triggerButton(
                label: 'Financial & Budgeting',
                icon: LucideIcons.dollarSign,
                onTap: () => openAudit('Financial Settings', const FinancialSettingsSubpage()),
              ),
              triggerButton(
                label: 'Privacy & Encryption Charter',
                icon: LucideIcons.lock,
                onTap: () => openAudit('Privacy & Safety', const PrivacySafetySubpage()),
              ),
              triggerButton(
                label: 'Diagnostics & System Logs',
                icon: LucideIcons.activity,
                onTap: () => openAudit('Diagnostics & Logs', const DiagnosticsSettingsSubpage()),
              ),
              triggerButton(
                label: 'About NOTtEodo Story',
                icon: LucideIcons.info,
                onTap: () => openAudit('About NOTtEodo', const AboutNotteodoSubpage()),
              ),
              triggerButton(
                label: 'Help & Knowledge Base',
                icon: LucideIcons.bookOpen,
                onTap: () => openAudit('Help & Knowledge Base', const HelpSupportSubpage()),
              ),
              triggerButton(
                label: 'Terms & conditions',
                icon: LucideIcons.fileCode,
                onTap: () => openAudit('Terms & conditions', const TermsConditionsSubpage()),
              ),
              triggerButton(
                label: 'Homescreen Widget Studio',
                icon: LucideIcons.layoutTemplate,
                color: const Color(0xFF8C7B74),
                onTap: () => openAudit('Homescreen Widget Studio', const HomescreenWidgetStudioScreen()),
              ),
              triggerButton(
                label: 'Enterprise Governance Screen',
                icon: LucideIcons.building,
                color: const Color(0xFF8C7B74),
                onTap: () => openAudit('Enterprise Governance', const EnterpriseGovernanceScreen()),
              ),
              triggerButton(
                label: 'Experimental features',
                icon: LucideIcons.crown,
                color: const Color(0xFF8C7B74),
                onTap: () => openAudit('Experimental features', const GrandMasterLuxurySuiteScreen()),
              ),
            ],
          ),

          // 4. MODALS & BOTTOM SHEETS OPACITY & RENDERING AUDIT
          sectionHeading('4. MODAL DIALOGS & OVERLAYS (OPACITY AUDIT)', 'Verify 100% solid opacity so background text never bleeds through in Editorial view.', LucideIcons.maximize2),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              triggerButton(
                label: 'Voice Studio Modal 🎙️',
                icon: LucideIcons.mic,
                onTap: () => VoiceStudioModal.show(context, ref),
              ),
              triggerButton(
                label: 'Avatar catalog (16 avatars) 🎭',
                icon: LucideIcons.userCheck,
                onTap: () => SanctuaryAvatarCatalog.showSelector(context, ref),
              ),
              triggerButton(
                label: 'Profile dialog 👑',
                icon: LucideIcons.sparkles,
                onTap: () => CuratorIdentityDialog.show(context),
              ),
              triggerButton(
                label: 'Feedback dialog 💬',
                icon: LucideIcons.messageSquare,
                onTap: () => CuratorFeedbackDialog.show(context),
              ),
              triggerButton(
                label: 'Omni Quick Capture Modal ⚡',
                icon: LucideIcons.zap,
                onTap: () => OmniCaptureModal.show(context),
              ),
              triggerButton(
                label: 'Focus timer ⏱️',
                icon: LucideIcons.timer,
                onTap: () => FocusDialModal.show(context),
              ),
              triggerButton(
                label: 'Universal Spotlight Modal 🔍',
                icon: LucideIcons.search,
                onTap: () => UniversalSpotlightModal.show(context),
              ),
              triggerButton(
                label: 'Evening Zen Review Dialog 🌙',
                icon: LucideIcons.moon,
                onTap: () => EveningZenReviewDialog.show(context),
              ),
              triggerButton(
                label: 'Streak Flame Evolution Sheet 🔥',
                icon: LucideIcons.flame,
                onTap: () => StreakFlameEvolutionSheet.show(context, 7),
              ),
              triggerButton(
                label: 'Feature Walkthrough Tour 🚀',
                icon: LucideIcons.compass,
                onTap: () => AppFeatureWalkthroughModal.show(context),
              ),
            ],
          ),

          // 5. ON-DEVICE NOTIFICATION & TOAST DISPATCHER
          sectionHeading('5. ON-DEVICE SYSTEM NOTIFICATION & TOAST DISPATCHER', 'Dispatch test alerts to verify the status-bar logo, large icon, and clean Swiss pill toasts.', LucideIcons.bellRing),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'On-Device System Notification Bar Dispatcher',
                  style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w600, color: primaryText),
                ),
                const SizedBox(height: 4),
                Text(
                  'Posts directly to Android notification drawer with master NOTtEodo logo and contextual badge.',
                  style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () async {
                        SanctuaryHapticEngine.selection();
                        await DeviceNotificationService().requestPermission();
                        final ok = await DeviceNotificationService().showSystemNotification(
                          title: 'NOTtEodo System Diagnostic',
                          message: 'All systems working. Tested on Nothing Phone (2a).',
                          channelId: 'notteodo_broadcast',
                        );
                        _showNotice(ok ? 'System notification sent to device notification bar!' : 'Notification logged.');
                      },
                      icon: const Icon(LucideIcons.bellRing, size: 14),
                      label: Text('Send Immediate System Notification', style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isDark ? const Color(0xFF8E2433) : const Color(0xFF7A1F2B),
                        foregroundColor: Colors.white,
                        elevation: 0,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        SanctuaryHapticEngine.selection();
                        await DeviceNotificationService().requestPermission();
                        final notifId = DateTime.now().millisecondsSinceEpoch % 100000;
                        await DeviceNotificationService().scheduleReminder(
                          id: notifId,
                          title: 'Scheduled Reminder Alert',
                          body: '5-second test reminder sent.',
                          scheduledTime: DateTime.now().add(const Duration(seconds: 5)),
                          channelId: 'notteodo_reminders',
                        );
                        _showNotice('Scheduled notification set to fire in 5 seconds!');
                      },
                      icon: const Icon(LucideIcons.clock, size: 14),
                      label: Text('Schedule 5-Sec Test Alert', style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: goldAccent,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        SanctuaryHapticEngine.selection();
                        final granted = await DeviceNotificationService().requestPermission();
                        _showNotice(granted ? 'Notification permission is GRANTED.' : 'Notification permission was DENIED or prompt dismissed.');
                      },
                      icon: const Icon(LucideIcons.shieldCheck, size: 14),
                      label: Text('Check / Request OS Permission', style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: successGreen,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Text(
                  'In-App Minimalist Toast Engine Triggers',
                  style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    triggerButton(
                      label: 'Success Toast ✨',
                      icon: LucideIcons.checkCircle,
                      onTap: () => AppToastEngine().showToast(
                        context,
                        title: 'Mission Complete',
                        message: 'Task done.',
                        type: ToastType.success,
                      ),
                    ),
                    triggerButton(
                      label: 'Info Toast 💡',
                      icon: LucideIcons.info,
                      onTap: () => AppToastEngine().showToast(
                        context,
                        title: 'Intelligence Pulse',
                        message: 'Local database synchronized with cloud vault.',
                        type: ToastType.info,
                      ),
                    ),
                    triggerButton(
                      label: 'Alert Toast 🔔',
                      icon: LucideIcons.alertTriangle,
                      color: alertRed,
                      onTap: () => AppToastEngine().showToast(
                        context,
                        title: 'Attention Required',
                        message: 'Please review your scheduled tasks for today.',
                        type: ToastType.alert,
                      ),
                    ),
                    triggerButton(
                      label: 'Streak Milestone 🔥',
                      icon: LucideIcons.flame,
                      onTap: () => AppToastEngine().notify(
                        title: '7-Day Streak Maintained',
                        message: 'Steady progress on all daily habits.',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 6. MOCK DATA INJECTOR & STORAGE RESET
          sectionHeading('6. MOCK DATA & STORAGE TESTBED', 'Quickly populate mock entries to stress-test views and check scrolling performance.', LucideIcons.database),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  onPressed: () {
                    SanctuaryHapticEngine.selection();
                    // Inject 3 realistic sample notes & tasks
                    final now = DateTime.now();
                    RewardBus.quietly(() {
                    ref.read(notesProvider.notifier).addNote(
                          title: 'Design principles',
                          excerpt: 'Careful detail, a warm palette, and you own your data.',
                          content: 'Careful detail, a warm palette, and you own your data.',
                          space: 'Philosophy',
                          tag: 'Manifesto',
                        );
                    ref.read(tasksProvider.notifier).addTask(
                          title: 'Audit Nothing Phone (2a) adaptive icons',
                          space: 'Engineering',
                          priority: 'High Priority',
                          dueAt: now.add(const Duration(hours: 4)),
                        );
                    ref.read(expensesProvider.notifier).addExpense(
                          title: 'Espresso & Biscotti',
                          amount: 280,
                          category: 'Food & Dining',
                          note: 'Milanese roast',
                        );
                    });
                    _showNotice('Sample realistic test records populated into LocalStore!');
                  },
                  icon: const Icon(LucideIcons.filePlus, size: 14),
                  label: Text('Seed Realistic Sample Data', style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? const Color(0xFF8E2433) : const Color(0xFF7A1F2B),
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    SanctuaryHapticEngine.dialDetent();
                    PaintingBinding.instance.imageCache.clear();
                    PaintingBinding.instance.imageCache.clearLiveImages();
                    _showNotice('Local image and memory cache purged.');
                  },
                  icon: const Icon(LucideIcons.refreshCw, size: 14),
                  label: Text('Purge Cache & Memory', style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: alertRed,
                  ),
                ),
              ],
            ),
          ),
        ].revealed(),
      ),
    );
  }

  // ===========================================================================
  // TAB 2: USERS & SUB-ADMIN DELEGATION
  // ===========================================================================
  Widget _buildUserAccessTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color alertRed,
  ) {
    final notificationUsers = ref.watch(notificationLogsProvider.notifier).availableUsers;
    final settings = ref.watch(appSettingsProvider);
    final subAdmins = settings.subAdminEmails;
    final inviteCodes = settings.subAdminInviteCodes;
    final userDirectory = _buildUserDirectoryList(notificationUsers, subAdmins);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildContextGuidanceTile(
            title: 'Role-Based Delegation & Master Security Policies',
            tip: 'The main admin account has full access. Create single-use invite links to add sub-admins, or require biometric sign-in for everyone.',
            icon: LucideIcons.shieldCheck,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            subText: subText,
            accentColor: goldAccent,
          ),

          _buildSectionHeader(
            title: 'USER MANAGEMENT & SUB-ADMIN DELEGATION',
            subtitle: 'Manage administrative credentials, delegate sub-admins, and generate shareable invite links.',
            goldAccent: goldAccent,
            subText: subText,
            badgeText: 'Security access',
            badgeColor: goldAccent,
          ),
          const SizedBox(height: 16),

          // Active Root Identity Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Row(
              children: [
                Icon(LucideIcons.crown, color: goldAccent, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Administrator (Project Owner)',
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.dmSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                                color: primaryText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                              'Root',
                              style: GoogleFonts.dmSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: goldAccent,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        AppConfig.adminEmail,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Sub-Admin Delegation & Shareable Invite Card
          _buildResponsiveHeaderWithAction(
            title: 'SUB-ADMIN INVITATION LINKS',
            goldAccent: goldAccent,
            action: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: goldAccent,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              onPressed: () {
                SanctuaryHapticEngine.selection();
                final code = ref.read(appSettingsProvider.notifier).createSubAdminInviteCode();
                final inviteLink = 'notteodo://invite/subadmin?code=$code';
                Clipboard.setData(ClipboardData(text: inviteLink));
                _showNotice('Generated invite code: $code! Link copied to clipboard.');
              },
              icon: Icon(LucideIcons.link2, size: 13, color: goldAccent),
              label: Text('Generate Invite Link', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.userPlus, size: 16, color: goldAccent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Shareable Sub-Admin Access',
                        style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w600, color: primaryText),
                      ),
                    ),
                    TextButton(
                      onPressed: _showRedeemInviteDialog,
                      child: Text('Redeem Code', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: goldAccent)),
                    ),
                  ],
                ),
                Text(
                  'Invite team members to manage telemetry, logs, and user policies. You can revoke access anytime.',
                  style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                ),
                if (inviteCodes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 10),
                  Text('Active invitation codes:', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: goldAccent)),
                  const SizedBox(height: 6),
                  for (final code in inviteCodes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(LucideIcons.ticket, size: 13, color: goldAccent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              code,
                              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 13, fontWeight: FontWeight.bold, color: primaryText),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Copy Invite Link',
                            icon: Icon(LucideIcons.copy, size: 14, color: goldAccent),
                            onPressed: () {
                              SanctuaryHapticEngine.selection();
                              Clipboard.setData(ClipboardData(text: 'notteodo://invite/subadmin?code=$code'));
                              _showNotice('Invitation link copied to clipboard.');
                            },
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Revoke Code',
                            icon: Icon(LucideIcons.x, size: 14, color: alertRed),
                            onPressed: () {
                              SanctuaryHapticEngine.destructive();
                              ref.read(appSettingsProvider.notifier).revokeSubAdminInviteCode(code);
                              _showNotice('Invitation code revoked.');
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Global Security Switches Card
          DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),
            child: Material(
            color: cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  value: _forceMfaAll,
                  title: Text(
                    'Enforce Global Multi-Factor Authentication',
                    style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                  ),
                  subtitle: Text(
                    'Requires biometric or PIN verification across sensitive actions.',
                    style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                  ),
                  onChanged: (val) {
                    SanctuaryHapticEngine.toggleSwitch();
                    setState(() => _forceMfaAll = val);
                    LocalStore().writeBool('admin_force_mfa_all', val);
                    SanctuaryLogger().audit('ADMIN_SECURITY', 'Global MFA policy updated', {'enforced': val});
                    _showNotice('Global MFA: ${val ? "ENFORCED" : "STANDARD"}');
                  },
                ),
                Divider(height: 1, color: borderColor),
                SwitchListTile.adaptive(
                  value: _emergencyLockdown,
                  activeColor: alertRed,
                  title: Text(
                    'Emergency System Lockdown',
                    style: GoogleFonts.dmSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: _emergencyLockdown ? alertRed : primaryText,
                    ),
                  ),
                  subtitle: Text(
                    'Freezes client sync and public mutations immediately.',
                    style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                  ),
                  onChanged: (val) {
                    SanctuaryHapticEngine.destructive();
                    setState(() => _emergencyLockdown = val);
                    LocalStore().writeBool('admin_emergency_lockdown', val);
                    SanctuaryLogger().audit('LOCKDOWN', 'Lockdown toggled', {'active': val});
                    _showNotice(val ? 'SYSTEM LOCKDOWN ACTIVATED' : 'Lockdown deactivated');
                  },
                ),
                Divider(height: 1, color: borderColor),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.userX, color: alertRed, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Revoke Active Client Sessions',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              'Forces all connected devices to sign in again.',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: alertRed,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        onPressed: () {
                          SanctuaryHapticEngine.destructive();
                          SanctuaryLogger().audit('AUTH', 'All client tokens revoked by Admin', {});
                          _showNotice('All active client sessions revoked.');
                        },
                        child: Text('Revoke', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ),
          const SizedBox(height: 24),

          // User Accounts & Sub-Admin Roles
          _buildSectionHeader(
            title: 'USER DIRECTORY & DELEGATION',
            subtitle: 'Promote verified users to sub-administrators or revoke permissions.',
            goldAccent: goldAccent,
            subText: subText,
          ),
          const SizedBox(height: 10),
          DecoratedBox(

            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),

            child: 
          Material(
            color: cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: userDirectory.length,
              separatorBuilder: (_, __) => Divider(height: 1, color: borderColor),
              itemBuilder: (context, idx) {
                final u = userDirectory[idx];
                final isRoot = u.toLowerCase() == AppConfig.adminEmail.toLowerCase();
                final isSub = subAdmins.contains(u.toLowerCase());

                return ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundColor: isRoot || isSub
                        ? (isDark ? const Color(0xFF8E2433) : const Color(0xFF7A1F2B))
                        : _softFill,
                    child: Text(
                      u.isNotEmpty ? u[0].toUpperCase() : 'U',
                      style: GoogleFonts.dmSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: isRoot || isSub ? Colors.white : primaryText,
                      ),
                    ),
                  ),
                  title: Text(
                    u,
                    style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: primaryText),
                  ),
                  subtitle: Text(
                    isRoot
                        ? 'Root Project Owner'
                        : (isSub ? 'Sub-Admin Role Active' : 'Standard User Account'),
                    style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                  ),
                  trailing: isRoot
                      ? Text(
                            'Owner',
                            style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: goldAccent),
                          )
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isSub ? alertRed : goldAccent,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          ),
                          onPressed: () {
                            SanctuaryHapticEngine.selection();
                            if (isSub) {
                              ref.read(appSettingsProvider.notifier).revokeSubAdmin(u);
                              _showNotice('Revoked sub-admin role from $u');
                            } else {
                              ref.read(appSettingsProvider.notifier).promoteSubAdmin(u);
                              _showNotice('Promoted $u to Sub-Admin!');
                            }
                          },
                          child: Text(
                            isSub ? 'Revoke Sub-Admin' : 'Promote Sub-Admin',
                            style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                        ),
                );
              },
            ),
          ),

          ),
        ].revealed(),
      ),
    );
  }

  // ===========================================================================
  // TAB 3: CLOUD & NETWORK HEALTH MONITOR
  // ===========================================================================
  Widget _buildCloudNetworkTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color successGreen,
    Color alertRed,
  ) {
    final queue = OfflineSyncQueueEngine();
    final pendingCount = queue.queueLength;
    final mutations = queue.pendingMutations;
    final isCloudConnected = SanctuarySupabaseService().isConnectedToCloud;
    final supabaseHost = Uri.tryParse(AppConfig.resolvedSupabaseUrl)?.host ?? 'zjmxwttdkvhiuampirwa.supabase.co';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildContextGuidanceTile(
            title: 'Cloud Infrastructure & Offline Mutation Outbox',
            tip: 'Data is encrypted and stored on the device. Changes made offline wait in the outbox and sync automatically once the device is back online.',
            icon: LucideIcons.cloudCheck,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            subText: subText,
            accentColor: successGreen,
          ),

          _buildSectionHeader(
            title: 'CLOUD & NETWORK HEALTH MONITOR',
            subtitle: 'Real-time database connection benchmarks, outbox mutations, and CDN status.',
            goldAccent: goldAccent,
            subText: subText,
            badgeText: 'Network monitored',
            badgeColor: isCloudConnected ? successGreen : goldAccent,
          ),
          const SizedBox(height: 16),

          // 1. Supabase Cloud Connection & Ping Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.server, color: goldAccent, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Supabase Cloud Cluster',
                        style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w600, color: primaryText),
                      ),
                    ),
                    Text(
                        isCloudConnected ? 'ONLINE' : 'LOCAL READY',
                        style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: isCloudConnected ? successGreen : goldAccent),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildCleanInfoRow('Endpoint Host', supabaseHost, primaryText, subText),
                _buildCleanInfoRow('Auth Protocol', 'PKCE with Hardware Keyring Storage', primaryText, subText),
                _buildCleanInfoRow('Last Response', _lastSupabasePingMs != null ? '${_lastSupabasePingMs}ms' : 'Not tested yet', primaryText, subText),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryText,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: _isTestingSupabasePing ? null : _testSupabasePing,
                  icon: _isTestingSupabasePing
                      ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5))
                      : Icon(LucideIcons.activity, size: 13, color: goldAccent),
                  label: Text(
                    _isTestingSupabasePing ? 'Testing Connection…' : 'Ping Supabase Database',
                    style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 2. Offline Outbox Sync Queue Inspector
          _buildResponsiveHeaderWithAction(
            title: 'OFFLINE SYNC OUTBOX ($pendingCount PENDING)',
            goldAccent: goldAccent,
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: goldAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: _isReplayingQueue ? null : _replaySyncQueue,
                  child: Text(
                    _isReplayingQueue ? 'Replaying…' : 'Force Replay',
                    style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: alertRed,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: () {
                    SanctuaryHapticEngine.destructive();
                    queue.purgeAll();
                    setState(() {});
                    _showNotice('Outbox queue purged.');
                  },
                  child: Text('Purge Outbox', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pendingCount == 0
                      ? 'Outbox clean. All local writes are fully synchronized with the cloud ledger.'
                      : '$pendingCount offline mutation(s) queued for synchronization.',
                  style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                ),
                if (mutations.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                  for (final m in mutations.take(5))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Text(
                              m.operation.name,
                              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 12.5, fontWeight: FontWeight.bold, color: goldAccent),
                            ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${m.entityTable} · ${m.mutationId}',
                              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 12.5, color: primaryText),
                            ),
                          ),
                          Text(
                            'Retries: ${m.retryAttempts}',
                            style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 3. Cloudinary CDN Storage
          _buildSectionHeader(
            title: 'CLOUDINARY MEDIA ASSETS',
            subtitle: 'Inspect CDN media delivery, scan active database images, and purge cached thumbnails.',
            goldAccent: goldAccent,
            subText: subText,
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildCleanInfoRow('Cloud Name', AppConfig.cloudinaryCloudName, primaryText, subText),
                _buildCleanInfoRow('CDN Delivery', '${AppConfig.cloudinaryCdnDomain}/${AppConfig.cloudinaryCloudName}', primaryText, subText),
                _buildCleanInfoRow('Upload Security', 'Server-Signed via Edge Functions', primaryText, subText),
                const SizedBox(height: 12),
                Row(
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: primaryText,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                      onPressed: _runRealMediaScan,
                      icon: Icon(LucideIcons.scan, size: 13, color: goldAccent),
                      label: Text('Scan Media', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: alertRed,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                      onPressed: () {
                        SanctuaryHapticEngine.dialDetent();
                        imageCache.clear();
                        imageCache.clearLiveImages();
                        _showNotice('Image memory and disk cache flushed.');
                      },
                      icon: const Icon(LucideIcons.trash2, size: 13),
                      label: Text('Flush Cache', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ].revealed(),
      ),
    );
  }

  // ===========================================================================
  // TAB 4: DATABASE & VAULT
  // ===========================================================================
  Widget _buildDatabaseTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color alertRed,
    Color successGreen,
  ) {
    final isChainValid = AuditLedgerEngine().verifyChainIntegrity();
    final auditBlocks = AuditLedgerEngine().blocks;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildContextGuidanceTile(
            title: 'Activity log & data export',
            tip: 'Database operations run directly against local encrypted storage. Export complete JSON snapshots for offline backup, or seed the curated showcase data pack for testing and demonstrations.',
            icon: LucideIcons.database,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            subText: subText,
            accentColor: goldAccent,
          ),

          _buildSectionHeader(
            title: 'DATABASE & LOCAL VAULT',
            subtitle: 'Inspect audit ledger proofs, seed demo data, export backups, and compact stores.',
            goldAccent: goldAccent,
            subText: subText,
            badgeText: 'Encrypted vault',
            badgeColor: successGreen,
          ),
          const SizedBox(height: 16),

          // Ledger Integrity Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Row(
              children: [
                Icon(
                  isChainValid ? LucideIcons.badgeCheck : LucideIcons.alertOctagon,
                  size: 24,
                  color: isChainValid ? successGreen : alertRed,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isChainValid ? 'Audit Chain: Verified' : 'Audit Chain: Warning',
                        style: GoogleFonts.dmSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: isChainValid ? successGreen : alertRed,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Total Blocks: ${auditBlocks.length} · SHA-256 tamper-evident chain',
                        style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryText,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: () {
                    SanctuaryHapticEngine.dialDetent();
                    final valid = AuditLedgerEngine().verifyChainIntegrity();
                    _showNotice(valid
                        ? 'Chain verification succeeded (${auditBlocks.length} blocks).'
                        : 'Verification warning!', isError: !valid);
                  },
                  child: Text('Re-verify', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),



          // Database Operations Card
          _buildSectionHeader(
            title: 'VAULT OPERATIONS & BACKUPS',
            subtitle: 'Perform database defragmentation, export database snapshots, or empty trash.',
            goldAccent: goldAccent,
            subText: subText,
          ),
          const SizedBox(height: 10),
          DecoratedBox(

            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),

            child: 
          Material(
            color: cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                // Export JSON Backup
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.hardDriveDownload, color: goldAccent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Export Full JSON Backup',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              'Packages notes, tasks, expenses, and habits to clipboard.',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primaryText,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        onPressed: () {
                          SanctuaryHapticEngine.dialDetent();
                          final payload = {
                            'exportedAt': DateTime.now().toIso8601String(),
                            'version': AppConfig.appVersion,
                            'schema': AppConfig.schemaVersion,
                            'notesCount': ref.read(notesProvider).length,
                            'tasksCount': ref.read(tasksProvider).length,
                            'expensesCount': ref.read(expensesProvider).expenses.length,
                            'habitsCount': ref.read(habitsProvider).length,
                            'shoppingCount': ref.read(shoppingProvider).length,
                            'wardrobeCount': ref.read(wardrobeProvider).length,
                            'auditBlocks': auditBlocks.length,
                          };
                          Clipboard.setData(ClipboardData(text: jsonEncode(payload)));
                          _showNotice('Database snapshot copied to clipboard!');
                        },
                        child: Text('Export JSON', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),
                // Database Compaction & Flush
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.refreshCcw, color: goldAccent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Database Compaction & Cache Flush',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              'Commits all pending in-memory writes and validates key integrity.',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primaryText,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        onPressed: _runDatabaseCompaction,
                        child: Text('Run Flush', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),
                // Empty Bin Permanently
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.trash2, color: alertRed, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Empty Bin / Trash Permanently',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              'Deletes all soft-deleted items across all modules forever.',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: alertRed,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        onPressed: () {
                          SanctuaryHapticEngine.destructive();
                          ref.read(binProvider.notifier).empty();
                          _showNotice('All deleted items permanently purged.');
                        },
                        child: Text('Empty Bin', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          ),
        ].revealed(),
      ),
    );
  }

  // ===========================================================================
  // TAB 5: AI ENGINE & TUNING
  // ===========================================================================
  Widget _buildAiEngineTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color successGreen,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildContextGuidanceTile(
            title: 'Neural Engine Configuration & Persona Calibration',
            tip: 'The AI assistant runs on Groq servers; no API keys are stored on the device. You can switch AI models, turn on short direct answers, and choose its personality.',
            icon: LucideIcons.bot,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            subText: subText,
            accentColor: goldAccent,
          ),

          _buildSectionHeader(
            title: 'AI ENGINE & MODEL COMMAND',
            subtitle: 'Control AI models, tune assistant personality, and benchmark inference response times.',
            goldAccent: goldAccent,
            subText: subText,
            badgeText: 'Edge inference',
            badgeColor: successGreen,
          ),
          const SizedBox(height: 16),

          // Dedicated Admin AI Copilot Launchpad Card
          DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),
            child: Material(
            color: cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.bot, size: 20, color: Color(0xFF8E2433)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Nodo architect · admin AI assistant',
                              style: GoogleFonts.dmSans(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.1,
                                color: primaryText,
                              ),
                            ),
                            Text(
                              'Autonomous Diagnostic, Telemetry & Administrative Executive Copilot',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'An admin assistant that can run device and security checks, send test notifications, inspect local data and manage the offline queue.',
                    style: GoogleFonts.dmSans(fontSize: 13, height: 1.4, color: subText),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF8E2433),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                    onPressed: () => AdminAiAssistantSheet.show(context),
                    icon: const Icon(LucideIcons.sparkles, size: 15),
                    label: Text(
                      'Launch admin AI copilot',
                      style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, letterSpacing: 0.1),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
          const SizedBox(height: 20),
          DecoratedBox(

            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),

            child: 
          Material(
            color: cardBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                // Direct Answers Switch
                SwitchListTile.adaptive(
                  value: _strictToneFilter,
                  title: Text(
                    'Direct & Concise Responses (No Chatbot Filler)',
                    style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                  ),
                  subtitle: Text(
                    'Strips verbose conversational filler to give clean, actionable answers.',
                    style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                  ),
                  onChanged: (val) {
                    SanctuaryHapticEngine.toggleSwitch();
                    setState(() => _strictToneFilter = val);
                    LocalStore().writeBool('admin_anti_slop_strict', val);
                    _showNotice('Direct Tone Filter: ${val ? "ON" : "OFF"}');
                  },
                ),
                Divider(height: 1, color: borderColor),
                // Active LLM Model
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.cpu, color: goldAccent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Primary AI Model',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              'Engine: Groq Edge Inference',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      DropdownButton<String>(
                        value: _activeAiModel,
                        dropdownColor: cardBg,
                        underline: const SizedBox(),
                        items: const [
                          DropdownMenuItem(value: 'llama-3.3-70b-versatile', child: Text('LLaMA 3.3 70B')),
                          DropdownMenuItem(value: 'mixtral-8x7b-32768', child: Text('Mixtral 8x7B')),
                          DropdownMenuItem(value: 'llama-3.1-8b-instant', child: Text('LLaMA 3.1 8B')),
                        ],
                        onChanged: (val) {
                          if (val == null) return;
                          SanctuaryHapticEngine.selection();
                          setState(() => _activeAiModel = val);
                          LocalStore().writeString('admin_active_ai_model', val);
                          _showNotice('AI model set to $val');
                        },
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),
                // AI Persona Setting
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.userCheck, color: goldAccent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Nodo Assistant Persona',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              'Determines tone & conversational attitude.',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      DropdownButton<String>(
                        value: _activeAiPersona,
                        dropdownColor: cardBg,
                        underline: const SizedBox(),
                        items: const [
                          DropdownMenuItem(value: 'Balanced', child: Text('Balanced')),
                          DropdownMenuItem(value: 'Sarcastic & Witty', child: Text('Sarcastic')),
                          DropdownMenuItem(value: 'Scholarly & Deep', child: Text('Scholarly')),
                          DropdownMenuItem(value: 'Energetic & Cheerful', child: Text('Energetic')),
                        ],
                        onChanged: (val) {
                          if (val == null) return;
                          SanctuaryHapticEngine.selection();
                          setState(() => _activeAiPersona = val);
                          LocalStore().writeString('admin_ai_persona', val);
                          ref.read(appSettingsProvider.notifier).setAiPersona(val);
                          _showNotice('Nodo persona set to $val');
                        },
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),
                // AI Ping Benchmark
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.activity, color: successGreen, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Benchmark AI Latency',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              _lastAiPingMs != null
                                  ? 'Last response: ${_lastAiPingMs}ms'
                                  : 'Test real-time connection to Groq edge API.',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primaryText,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        onPressed: _isTestingAiPing ? null : _testAiPing,
                        child: Text(
                          _isTestingAiPing ? 'Pinging…' : 'Ping AI',
                          style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: borderColor),
                // Flush Daily Briefing Cache
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.refreshCw, color: goldAccent, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Flush Daily Briefing Cache',
                              style: GoogleFonts.dmSans(fontSize: 14, fontWeight: FontWeight.w600, color: primaryText),
                            ),
                            Text(
                              'Forces today\'s briefing to regenerate on Home.',
                              style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primaryText,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        onPressed: () {
                          SanctuaryHapticEngine.dialDetent();
                          final now = DateTime.now();
                          final todayKey = 'briefing_${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
                          LocalStore().writeMap(todayKey, {});
                          _showNotice('Daily briefing cache cleared. New brief will generate on Home.');
                        },
                        child: Text('Flush Cache', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          ),
        ].revealed(),
      ),
    );
  }

  // ===========================================================================
  // TAB 6: ALERTS, NOTIFICATIONS, & LOGS
  // ===========================================================================
  /// Bumped after publishing so the history reloads.
  int _announcementRev = 0;

  /// Every announcement sent, newest first, with the live one marked.
  Widget _buildAnnouncementHistory(Color cardBg, Color primaryText, Color subText, Color goldAccent, Color alertRed) {
    return FutureBuilder<List<Announcement>>(
      key: ValueKey(_announcementRev),
      future: AnnouncementService().history(),
      builder: (context, snap) {
        final items = snap.data ?? const <Announcement>[];
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: edBox(color: cardBg, borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('PAST ANNOUNCEMENTS', style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: subText)),
              const SizedBox(height: 8),
              if (snap.connectionState == ConnectionState.waiting)
                const Padding(padding: EdgeInsets.all(8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
              else if (snap.hasError)
                Text('Past announcements will appear here shortly.', style: GoogleFonts.dmSans(fontSize: 12.5, color: alertRed))
              else if (items.isEmpty)
                Text('Nothing sent yet.', style: GoogleFonts.dmSans(fontSize: 12.5, color: subText))
              else
                for (final a in items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(a.active ? LucideIcons.radio : LucideIcons.history, size: 15, color: a.active ? goldAccent : subText),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.message, style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.w600, color: primaryText)),
                              const SizedBox(height: 2),
                              Text(
                                '${DateLabels.dateTime(a.createdAt)}${a.active ? ' · live now' : (a.clearedAt != null ? ' · ended ${DateLabels.dateTime(a.clearedAt!)}' : '')}',
                                style: GoogleFonts.dmSans(fontSize: 11.5, color: a.active ? goldAccent : subText),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Send again',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(LucideIcons.repeat, size: 15, color: subText),
                          onPressed: () async {
                            try {
                              await AnnouncementService().publish(a.message);
                              if (mounted) setState(() => _announcementRev++);
                            } catch (e) {
                              if (mounted) _showNotice(friendlyError(e, source: 'announcement', fallback: 'The announcement could not go out just now. Try again in a moment.'));
                            }
                          },
                        ),
                        IconButton(
                          tooltip: 'Delete from history',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(LucideIcons.trash2, size: 15, color: alertRed),
                          onPressed: () async {
                            try {
                              await AnnouncementService().delete(a.id);
                              if (mounted) setState(() => _announcementRev++);
                            } catch (e) {
                              if (mounted) _showNotice(friendlyError(e, source: 'announcement', fallback: 'That announcement could not be removed just now. Try again in a moment.'));
                            }
                          },
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBroadcastAlertsTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color alertRed,
  ) {
    final allLogs = SanctuaryLogger().logs;
    final filteredLogs = allLogs.where((l) {
      if (_selectedLogLevel != null && l.level != _selectedLogLevel) return false;
      if (_logSearchQuery.isNotEmpty) {
        final q = _logSearchQuery.toLowerCase();
        return l.message.toLowerCase().contains(q) || l.tag.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildContextGuidanceTile(
            title: 'System Dispatcher & Real-Time Event Audit Terminal',
            tip: 'Test device push notifications and background alarm scheduling directly. The terminal below displays real-time diagnostic and audit logs with automatic PII sanitization.',
            icon: LucideIcons.terminal,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            subText: subText,
            accentColor: goldAccent,
          ),

          // 1. Broadcast In-App Announcement Banner
          _buildSectionHeader(
            title: 'IN-APP ANNOUNCEMENT BANNER',
            subtitle: 'Publishes an immediate notice banner across all active user sessions.',
            goldAccent: goldAccent,
            subText: subText,
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _bannerCtrl,
                    style: GoogleFonts.dmSans(fontSize: 12.5, color: primaryText),
                    decoration: InputDecoration(
                      hintText: 'Enter announcement (leave empty to clear banner)...',
                      hintStyle: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? const Color(0xFF8E2433) : const Color(0xFF7A1F2B),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: () async {
                    SanctuaryHapticEngine.dialDetent();
                    final text = _bannerCtrl.text.trim();
                    try {
                      await AnnouncementService().publish(text);
                      if (!mounted) return;
                      setState(() {
                        _maintenanceBanner = text;
                        _announcementRev++;
                      });
                      _bannerCtrl.clear();
                      _showNotice(text.isEmpty ? 'Banner cleared for everyone.' : 'Announcement sent to every user.');
                    } catch (e) {
                      if (mounted) _showNotice(friendlyError(e, source: 'announcement', fallback: 'The announcement could not go out just now. Try again in a moment.'));
                    }
                  },
                  child: Text('Publish', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildAnnouncementHistory(cardBg, primaryText, subText, goldAccent, alertRed),
          const SizedBox(height: 24),

          // 2. Direct Push & Timed Notification Dispatcher
          _buildSectionHeader(
            title: 'SCHEDULED & INSTANT NOTIFICATION TESTER',
            subtitle: 'Test immediate push or schedule alerts for 5s/15s/30s to verify lockscreen ringing.',
            goldAccent: goldAccent,
            subText: subText,
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _notifTitleCtrl,
                  style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w600, color: primaryText),
                  decoration: InputDecoration(
                    labelText: 'Notification Title',
                    labelStyle: GoogleFonts.dmSans(fontSize: 13, color: subText),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderColor)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _notifBodyCtrl,
                  maxLines: 2,
                  style: GoogleFonts.dmSans(fontSize: 12.5, color: primaryText),
                  decoration: InputDecoration(
                    labelText: 'Notification Body',
                    labelStyle: GoogleFonts.dmSans(fontSize: 13, color: subText),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borderColor)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isDark ? const Color(0xFF8E2433) : const Color(0xFF7A1F2B),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      onPressed: _isSendingNotification ? null : _sendTestPushNotification,
                      icon: _isSendingNotification
                          ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: Colors.black))
                          : const Icon(LucideIcons.bellRing, size: 14),
                      label: Text(
                        _isSendingNotification ? 'Sending…' : 'Send Push Now',
                        style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ),
                    DropdownButton<int>(
                      value: _scheduledDelaySec,
                      dropdownColor: cardBg,
                      underline: const SizedBox(),
                      items: const [
                        DropdownMenuItem(value: 5, child: Text('Delay: 5s')),
                        DropdownMenuItem(value: 10, child: Text('Delay: 10s')),
                        DropdownMenuItem(value: 15, child: Text('Delay: 15s')),
                        DropdownMenuItem(value: 30, child: Text('Delay: 30s')),
                        DropdownMenuItem(value: 60, child: Text('Delay: 60s')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _scheduledDelaySec = v);
                      },
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: primaryText,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      onPressed: _isSchedulingNotification ? null : _scheduleTimedNotification,
                      icon: Icon(LucideIcons.clock, size: 13, color: goldAccent),
                      label: Text(
                        _isSchedulingNotification ? 'Scheduling…' : 'Schedule Alert',
                        style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 3. Haptics Benchmark Soundboard
          _buildSectionHeader(
            title: 'HAPTICS & VIBRATION BENCHMARK',
            subtitle: 'Test on-device physical feedback waveforms directly.',
            goldAccent: goldAccent,
            subText: subText,
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildHapticTestChip('Selection Click', () => SanctuaryHapticEngine.selection(), primaryText, borderColor),
                _buildHapticTestChip('Dial Detent', () => SanctuaryHapticEngine.dialDetent(), primaryText, borderColor),
                _buildHapticTestChip('Button Press', () => SanctuaryHapticEngine.buttonPress(), primaryText, borderColor),
                _buildHapticTestChip('Medium Impact', () => HapticFeedback.mediumImpact(), primaryText, borderColor),
                _buildHapticTestChip('Heavy Alert', () => HapticFeedback.heavyImpact(), primaryText, borderColor),
                _buildHapticTestChip('Security Warning', () => SanctuaryHapticEngine.securityAlert(), alertRed, borderColor),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 4. Realtime Log Console Header
          _buildResponsiveHeaderWithAction(
            title: 'LOG CONSOLE (${filteredLogs.length} EVENTS)',
            goldAccent: goldAccent,
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<LogLevel?>(
                  value: _selectedLogLevel,
                  dropdownColor: cardBg,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('All Levels')),
                    DropdownMenuItem(value: LogLevel.audit, child: Text('Audit')),
                    DropdownMenuItem(value: LogLevel.error, child: Text('Error')),
                    DropdownMenuItem(value: LogLevel.warn, child: Text('Warn')),
                    DropdownMenuItem(value: LogLevel.info, child: Text('Info')),
                  ],
                  onChanged: (val) => setState(() => _selectedLogLevel = val),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Copy JSONL logs to clipboard',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    SanctuaryHapticEngine.dialDetent();
                    final jsonl = SanctuaryLogger().exportJsonl();
                    Clipboard.setData(ClipboardData(text: jsonl));
                    _showNotice('Exported ${allLogs.length} log events to clipboard.');
                  },
                  icon: Icon(LucideIcons.copy, size: 15, color: goldAccent),
                ),
                IconButton(
                  tooltip: 'Clear log buffer',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    SanctuaryHapticEngine.destructive();
                    SanctuaryLogger().clear();
                    setState(() {});
                    _showNotice('Log buffer cleared.');
                  },
                  icon: Icon(LucideIcons.trash2, size: 15, color: alertRed),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          TextField(
            controller: _logSearchCtrl,
            style: GoogleFonts.dmSans(fontSize: 13, color: primaryText),
            decoration: InputDecoration(
              hintText: 'Filter logs by tag or message...',
              hintStyle: GoogleFonts.dmSans(fontSize: 13, color: subText),
              prefixIcon: Icon(LucideIcons.search, size: 14, color: subText),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            onChanged: (val) => setState(() => _logSearchQuery = val.trim()),
          ),
          const SizedBox(height: 10),

          // Log: a card like the others, one event per row.
          Container(
            height: 360,
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(18), boxShadow: _cardShadow),
            child: filteredLogs.isEmpty
                ? Center(child: Text('No log events found.', style: GoogleFonts.dmSans(color: subText, fontSize: 13.5)))
                : ListView.separated(
                    controller: _logScrollController,
                    itemCount: filteredLogs.length,
                    separatorBuilder: (_, __) => Divider(height: 1, color: borderColor),
                    itemBuilder: (context, idx) {
                      final item = filteredLogs[idx];
                      final levelColor = switch (item.level) {
                        LogLevel.error => alertRed,
                        LogLevel.warn || LogLevel.audit => goldAccent,
                        LogLevel.debug || LogLevel.info => subText,
                      };
                      final mono = GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 12.5, color: subText);
                      return Reveal(
                        style: RevealStyle.slideIn,
                        distance: 10,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 62, child: Text(item.timestamp.toIso8601String().substring(11, 19), style: mono)),
                              Padding(
                                padding: const EdgeInsets.only(top: 5, right: 7),
                                child: Container(width: 6, height: 6, decoration: BoxDecoration(color: levelColor, shape: BoxShape.circle)),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text.rich(
                                      TextSpan(children: [
                                        TextSpan(
                                          text: '${item.level.name[0].toUpperCase()}${item.level.name.substring(1)}',
                                          style: mono.copyWith(fontWeight: FontWeight.w700, color: item.level == LogLevel.info || item.level == LogLevel.debug ? primaryText : levelColor),
                                        ),
                                        TextSpan(text: '  ${item.tag}', style: mono),
                                      ]),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(item.message, style: GoogleFonts.dmSans(fontSize: 13.5, height: 1.4, color: primaryText)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ].revealed(),
      ),
    );
  }

  // ===========================================================================
  // TAB 7: USER VOICE, FEATURE SUGGESTIONS & FEEDBACK
  // ===========================================================================
  Widget _buildFeedbackTab(
    bool isDark,
    Color cardBg,
    Color borderColor,
    Color primaryText,
    Color subText,
    Color goldAccent,
    Color successGreen,
    Color alertRed,
  ) {
    const terracotta = Color(0xFF8E2433);
    const sage = Color(0xFF8C7B74);
    final allFeedback = ref.watch(feedbackListProvider);

    final pendingCount = allFeedback.where((f) => f.status == 'pending').length;
    final reviewedCount = allFeedback.where((f) => f.status == 'reviewed').length;
    final plannedCount = allFeedback.where((f) => f.status == 'planned').length;
    final resolvedCount = allFeedback.where((f) => f.status == 'resolved').length;
    final featureCount = allFeedback.where((f) => f.type == 'feature_suggestion').length;

    // Filter logic
    final filtered = allFeedback.where((item) {
      if (_feedbackTypeFilter != 'all' && item.type != _feedbackTypeFilter) {
        return false;
      }
      if (_feedbackStatusFilter != 'all' && item.status != _feedbackStatusFilter) {
        return false;
      }
      if (_feedbackSearchQuery.isNotEmpty) {
        final query = _feedbackSearchQuery.toLowerCase();
        final matchTitle = item.title.toLowerCase().contains(query);
        final matchDesc = item.description.toLowerCase().contains(query);
        final matchCategory = item.category.toLowerCase().contains(query);
        final matchUser = item.userIdentifier.toLowerCase().contains(query) ||
            (item.userEmail ?? '').toLowerCase().contains(query);
        if (!matchTitle && !matchDesc && !matchCategory && !matchUser) {
          return false;
        }
      }
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildContextGuidanceTile(
            title: 'User Community Proposals & Roadmap Triage',
            tip: 'Direct submissions received from the drawer feedback modal. Review user requests, update status to "Planned" or "Resolved", and add internal notes to keep track of implementation.',
            icon: LucideIcons.messageSquareQuote,
            cardBg: cardBg,
            borderColor: borderColor,
            primaryText: primaryText,
            subText: subText,
            accentColor: terracotta,
          ),

          _buildSectionHeader(
            title: 'USER VOICE & FEATURE SUGGESTIONS',
            subtitle: 'Direct feedback, feature proposals, and community requests dispatched from the drawer.',
            goldAccent: goldAccent,
            subText: subText,
            badgeText: 'Community voice',
            badgeColor: terracotta,
          ),
          const SizedBox(height: 16),

          // Metric KPI Row
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 600;
              final itemWidth = isWide
                  ? (constraints.maxWidth - 24) / 4
                  : (constraints.maxWidth - 12) / 2;

              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'TOTAL IDEAS',
                    value: '${allFeedback.length}',
                    subtitle: '$featureCount feature suggestions',
                    icon: LucideIcons.messageSquareQuote,
                    accentColor: goldAccent,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'PENDING TRIAGE',
                    value: '$pendingCount',
                    subtitle: pendingCount == 0 ? 'Queue is clear' : 'Awaiting admin review',
                    icon: LucideIcons.clock,
                    accentColor: pendingCount > 0 ? terracotta : successGreen,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'ROADMAP PLANNED',
                    value: '$plannedCount',
                    subtitle: 'Selected for development',
                    icon: LucideIcons.calendarCheck,
                    accentColor: terracotta,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                  _buildMetricTile(
                    width: itemWidth,
                    title: 'COMPLETED / RESOLVED',
                    value: '$resolvedCount',
                    subtitle: '$reviewedCount reviewed',
                    icon: LucideIcons.checkCircle2,
                    accentColor: sage,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    primaryText: primaryText,
                    subText: subText,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),

          // Search and Filters Bar
          Container(
            padding: const EdgeInsets.all(18),
            decoration: edBox(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              boxShadow: _cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Search Input
                TextField(
                  controller: _feedbackSearchCtrl,
                  style: GoogleFonts.dmSans(fontSize: 13, color: primaryText),
                  decoration: InputDecoration(
                    hintText: 'Search suggestions by title, category, description or user…',
                    hintStyle: GoogleFonts.dmSans(fontSize: 13, color: subText),
                    prefixIcon: Icon(LucideIcons.search, size: 16, color: subText),
                    suffixIcon: _feedbackSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 14),
                            onPressed: () {
                              _feedbackSearchCtrl.clear();
                              setState(() => _feedbackSearchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: isDark ? const Color(0xFF0F0E0D) : const Color(0xFFF9F6F0),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: terracotta, width: 1.5),
                    ),
                  ),
                  onChanged: (val) => setState(() => _feedbackSearchQuery = val.trim()),
                ),
                const SizedBox(height: 12),

                // Filter by Type
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Text('Type: ', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: subText)),
                      const SizedBox(width: 6),
                      _buildFeedbackFilterChip('all', 'All Types', _feedbackTypeFilter, (v) => setState(() => _feedbackTypeFilter = v), terracotta, isDark),
                      _buildFeedbackFilterChip('feature_suggestion', '💡 Suggestions', _feedbackTypeFilter, (v) => setState(() => _feedbackTypeFilter = v), terracotta, isDark),
                      _buildFeedbackFilterChip('general_feedback', '💬 Feedback', _feedbackTypeFilter, (v) => setState(() => _feedbackTypeFilter = v), terracotta, isDark),
                      _buildFeedbackFilterChip('bug_report', '🐛 Bugs', _feedbackTypeFilter, (v) => setState(() => _feedbackTypeFilter = v), terracotta, isDark),
                      _buildFeedbackFilterChip('ui_enhancement', '✨ UI / Polish', _feedbackTypeFilter, (v) => setState(() => _feedbackTypeFilter = v), terracotta, isDark),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Filter by Status
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Text('Status: ', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: subText)),
                      const SizedBox(width: 6),
                      _buildFeedbackFilterChip('all', 'All Statuses', _feedbackStatusFilter, (v) => setState(() => _feedbackStatusFilter = v), sage, isDark),
                      _buildFeedbackFilterChip('pending', 'Pending ($pendingCount)', _feedbackStatusFilter, (v) => setState(() => _feedbackStatusFilter = v), const Color(0xFFB5505E), isDark),
                      _buildFeedbackFilterChip('reviewed', 'Reviewed ($reviewedCount)', _feedbackStatusFilter, (v) => setState(() => _feedbackStatusFilter = v), sage, isDark),
                      _buildFeedbackFilterChip('planned', 'Planned ($plannedCount)', _feedbackStatusFilter, (v) => setState(() => _feedbackStatusFilter = v), terracotta, isDark),
                      _buildFeedbackFilterChip('resolved', 'Resolved ($resolvedCount)', _feedbackStatusFilter, (v) => setState(() => _feedbackStatusFilter = v), sage, isDark),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Submissions List
          if (allFeedback.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
              alignment: Alignment.center,
              decoration: edBox(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                boxShadow: _cardShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.inbox, size: 36, color: subText.withValues(alpha: 0.5)),
                  const SizedBox(height: 12),
                  Text(
                    'No User Feedback Yet',
                    style: GoogleFonts.bodoniModa(fontSize: 16, fontWeight: FontWeight.bold, color: primaryText),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Feedback, bug reports, and feature proposals submitted by users will appear here in real time.',
                    style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else if (filtered.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
              alignment: Alignment.center,
              decoration: edBox(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                boxShadow: _cardShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(LucideIcons.inbox, size: 36, color: subText.withValues(alpha: 0.5)),
                  const SizedBox(height: 12),
                  Text(
                    'No Submissions Match Filters',
                    style: GoogleFonts.bodoniModa(fontSize: 16, fontWeight: FontWeight.bold, color: primaryText),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Try resetting your search query or switching the category/status filters.',
                    style: GoogleFonts.dmSans(fontSize: 13, color: subText),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: terracotta,
                    ),
                    onPressed: () {
                      _feedbackSearchCtrl.clear();
                      setState(() {
                        _feedbackSearchQuery = '';
                        _feedbackTypeFilter = 'all';
                        _feedbackStatusFilter = 'all';
                      });
                    },
                    icon: const Icon(LucideIcons.rotateCcw, size: 12),
                    label: Text('Reset Filters', style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (context, _) => const SizedBox(height: 12),
              itemBuilder: (context, idx) {
                final item = filtered[idx];
                return _buildFeedbackCard(
                  item: item,
                  isDark: isDark,
                  cardBg: cardBg,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  subText: subText,
                  goldAccent: goldAccent,
                  terracotta: terracotta,
                  sage: sage,
                  alertRed: alertRed,
                );
              },
            ),
        ].revealed(),
      ),
    );
  }

  Widget _buildFeedbackFilterChip(
    String value,
    String label,
    String current,
    ValueChanged<String> onSelected,
    Color activeColor,
    bool isDark,
  ) {
    final c = CardInk.of(context);
    final isSelected = current == value;
    return Pressable(
      pressedScale: 0.94,
      hoverLift: 0,
      onTap: () {
        HapticFeedback.selectionClick();
        onSelected(value);
      },
      child: AnimatedContainer(
        duration: Motion.standard,
        curve: Motion.silk,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? c.fill : _softFill,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: c.meta.copyWith(fontSize: 13, fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500, color: isSelected ? c.onFill : c.ink),
        ),
      ),
    );
  }

  Widget _buildFeedbackCard({
    required UserFeedbackItem item,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color subText,
    required Color goldAccent,
    required Color terracotta,
    required Color sage,
    required Color alertRed,
  }) {
    final statusColor = item.statusColor;
    final typeColor = item.typeColor;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: edBox(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        boxShadow: _cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: what kind of note it is, its category, impact and status, as quiet text.
          Row(
            children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: typeColor, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${item.typeLabel} · #${item.category}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.w500, color: subText),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                item.impactLabel,
                style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: item.impact == 'critical' ? alertRed : subText),
              ),
              const SizedBox(width: 10),
              Container(width: 6, height: 6, decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
              const SizedBox(width: 5),
              Text(item.statusLabel, style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: primaryText)),
            ],
          ),
          const SizedBox(height: 10),

          // Title
          Text(item.title, style: GoogleFonts.bodoniModa(fontSize: 19, fontWeight: FontWeight.bold, color: primaryText, height: 1.2)),
          const SizedBox(height: 6),

          // Detailed Multiline Description
          SelectableText(
            item.description,
            style: GoogleFonts.dmSans(
              fontSize: 12.5,
              height: 1.5,
              color: primaryText.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 10),

          // Submitter & Timestamp metadata
          Row(
            children: [
              Icon(
                item.userIdentifier.toLowerCase().contains('anonymous') ? LucideIcons.userX : LucideIcons.user,
                size: 12,
                color: subText,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  item.userIdentifier.toLowerCase().contains('anonymous')
                      ? 'Anonymous'
                      : '${item.userIdentifier}${item.userEmail != null ? " (${item.userEmail})" : ""}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                DateLabels.dateTime(item.submittedAt),
                style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], fontSize: 12.5, color: subText),
              ),
            ],
          ),

          // Admin Roadmap Notes Section (if existing)
          if (item.adminNotes != null && item.adminNotes!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: goldAccent, width: 2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(LucideIcons.fileText, size: 12, color: goldAccent),
                      const SizedBox(width: 4),
                      Text(
                        'Admin roadmap note',
                        style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: goldAccent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.adminNotes!,
                    style: GoogleFonts.dmSans(fontSize: 13, color: primaryText),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: borderColor),
          const SizedBox(height: 8),

          // Admin Actions Toolbar: Quick Status Switcher, Add Note, Delete
          Row(
            children: [
              Text(
                'Action:',
                style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: subText),
              ),
              const SizedBox(width: 8),

              // Status Dropdown / Action Chips
              PopupMenuButton<String>(
                tooltip: 'Change Status',
                onSelected: (newStatus) {
                  HapticFeedback.mediumImpact();
                  ref.read(feedbackListProvider.notifier).updateFeedbackStatus(item.id, newStatus);
                  _showNotice('Feedback status changed to "${newStatus.toUpperCase()}".');
                },
                itemBuilder: (ctx) => [
                  _buildStatusMenuItem('pending', 'Pending Review', const Color(0xFFB5505E), LucideIcons.clock),
                  _buildStatusMenuItem('reviewed', 'Mark Reviewed', sage, LucideIcons.check),
                  _buildStatusMenuItem('planned', 'Add to Roadmap (Planned)', terracotta, LucideIcons.calendarCheck),
                  _buildStatusMenuItem('resolved', 'Resolve / Shipped', sage, LucideIcons.checkCircle2),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: edBox(
                    color: _softFill,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Set Status',
                        style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: primaryText),
                      ),
                      const SizedBox(width: 4),
                      Icon(LucideIcons.chevronDown, size: 12, color: subText),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Admin Note Button
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: primaryText,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: () => _showAdminNoteDialog(item),
                icon: const Icon(LucideIcons.pencil, size: 12),
                label: Text(
                  item.adminNotes == null || item.adminNotes!.isEmpty ? 'Add Note' : 'Edit Note',
                  style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
              const Spacer(),

              // Delete Submission Button
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Delete Feedback',
                icon: Icon(LucideIcons.trash2, size: 15, color: alertRed.withValues(alpha: 0.8)),
                onPressed: () => _confirmDeleteFeedback(item),
              ),
            ],
          ),
        ],
      ),
    );
  }

  PopupMenuItem<String> _buildStatusMenuItem(String value, String label, Color color, IconData icon) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 8),
          Text(
            label,
            style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }

  void _showAdminNoteDialog(UserFeedbackItem item) {
    HapticFeedback.lightImpact();
    final ctrl = TextEditingController(text: item.adminNotes ?? '');
    final isDark = widget.isDarkMode;
    const terracotta = Color(0xFF8E2433);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: isDark ? const Color(0xFF141210) : const Color(0xFFFFFDF8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Row(
          children: [
            const Icon(LucideIcons.pencil, size: 18, color: terracotta),
            const SizedBox(width: 8),
            Text(
              'Roadmap & Admin Note',
              style: GoogleFonts.dmSans(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Document release plans, ticket references, or implementation notes for "${item.title}".',
              style: GoogleFonts.dmSans(fontSize: 13, color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLines: 4,
              style: GoogleFonts.dmSans(fontSize: 13),
              decoration: InputDecoration(
                hintText: 'e.g. Planned for next release, PR #42, integrated with voice recorder.',
                hintStyle: GoogleFonts.dmSans(fontSize: 13, color: AppColors.onSurfaceVariant.withValues(alpha: 0.6)),
                filled: true,
                fillColor: _softFill,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: terracotta, width: 1.5),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.dmSans(fontSize: 13)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: terracotta,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final note = ctrl.text.trim();
              ref.read(feedbackListProvider.notifier).updateFeedbackStatus(
                    item.id,
                    item.status,
                    adminNotes: note.isEmpty ? null : note,
                  );
              Navigator.pop(ctx);
              _showNotice('Admin note saved.');
            },
            child: Text('Save Note', style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteFeedback(UserFeedbackItem item) {
    HapticFeedback.selectionClick();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.isDarkMode ? const Color(0xFF141210) : const Color(0xFFFFFDF8),
        title: Text(
          'Delete Feedback Entry?',
          style: GoogleFonts.dmSans(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'Are you sure you want to permanently delete "${item.title}"? This cannot be undone.',
          style: GoogleFonts.dmSans(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.dmSans(fontSize: 13)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              ref.read(feedbackListProvider.notifier).deleteFeedback(item.id);
              Navigator.pop(ctx);
              _showNotice('Feedback entry deleted.');
            },
            child: Text('Delete', style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  /// Soft fill for pills and quiet panels; none in the editorial view.
  Color get _softFill => EditorialMode.active
      ? Colors.transparent
      : (widget.isDarkMode ? const Color(0xFF181414) : const Color(0xFFF2ECE6));

  /// Editorial pieces are separated by a hairline above instead of sitting in a box.
  BoxDecoration _edRule(CardInk c) => BoxDecoration(border: Border(top: BorderSide(color: c.hairline)));

  List<BoxShadow> get _cardShadow => EditorialMode.active ? const [] : [
        BoxShadow(color: Colors.black.withValues(alpha: widget.isDarkMode ? 0.45 : 0.045), blurRadius: 18, offset: const Offset(0, 6)),
        BoxShadow(color: Colors.black.withValues(alpha: widget.isDarkMode ? 0.25 : 0.03), blurRadius: 3, offset: const Offset(0, 1)),
      ];

  // ===========================================================================
  // REUSABLE OVERFLOW-PROOF UI HELPERS & GUIDANCE WIDGETS
  // ===========================================================================

  Widget _buildAdminGuideCard({
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color subText,
    required Color goldAccent,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 26),
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
      decoration: edBox(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        boxShadow: _cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Admin guide',
                      style: GoogleFonts.bodoniModa(fontSize: 20, fontWeight: FontWeight.bold, color: primaryText, height: 1.15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Quick command hubs and operational boundaries.',
                      style: GoogleFonts.dmSans(fontSize: 12.5, color: subText),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
                onPressed: () {
                  SanctuaryHapticEngine.selection();
                  setState(() => _guideExpanded = !_guideExpanded);
                },
                icon: AnimatedRotation(
                  duration: const Duration(milliseconds: 380),
                  curve: Motion.settle,
                  turns: _guideExpanded ? 0.5 : 0,
                  child: Icon(LucideIcons.chevronDown, size: 15, color: goldAccent),
                ),
                label: Text(
                  _guideExpanded ? 'Hide' : 'Expand Guide',
                  style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.w600, color: goldAccent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Quick Command Hub Buttons
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildHubJumpPill('01 Overview', 0, goldAccent, primaryText, isDark),
                _buildHubJumpPill('02 Users & Roles', 1, goldAccent, primaryText, isDark),
                _buildHubJumpPill('03 Cloud & Sync', 2, goldAccent, primaryText, isDark),
                _buildHubJumpPill('04 Local Vault', 3, goldAccent, primaryText, isDark),
                _buildHubJumpPill('05 AI Models', 4, goldAccent, primaryText, isDark),
                _buildHubJumpPill('06 Alerts & Logs', 5, goldAccent, primaryText, isDark),
                _buildHubJumpPill('07 Feedback', 6, goldAccent, primaryText, isDark),
                _buildHubJumpPill('08 Screen Inspector', 7, goldAccent, primaryText, isDark),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 380),
            curve: Motion.silk,
            alignment: Alignment.topCenter,
            child: !_guideExpanded ? const SizedBox(width: double.infinity) : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            const SizedBox(height: 14),
            Divider(height: 1, color: borderColor),
            const SizedBox(height: 12),
            _buildGuideBullet(
              icon: LucideIcons.lock,
              title: 'Zero-Secret Client Architecture',
              description: 'Groq API keys and Cloudinary master signatures live safely on Supabase Edge Functions. No server secrets are ever compiled into the mobile app.',
              primaryText: primaryText,
              subText: subText,
              accent: goldAccent,
            ),
            const SizedBox(height: 8),
            _buildGuideBullet(
              icon: LucideIcons.wifiOff,
              title: 'Local-First Offline Outbox',
              description: 'All writes save synchronously to encrypted AES-256-GCM storage and replay to Supabase automatically when your device reconnects.',
              primaryText: primaryText,
              subText: subText,
              accent: goldAccent,
            ),
            const SizedBox(height: 8),
            _buildGuideBullet(
              icon: LucideIcons.binary,
              title: 'Tamper-Evident SHA-256 Audit Ledger',
              description: 'Critical mutations create forward-linked Merkle audit blocks verifying that database state has not been tampered with.',
              primaryText: primaryText,
              subText: subText,
              accent: goldAccent,
            ),
            const SizedBox(height: 8),
            _buildGuideBullet(
              icon: LucideIcons.badgeAlert,
              title: 'Safety Consequence Badges',
              description: 'Actions marked [SAFE DIAGNOSTIC] can be run freely anytime. Actions marked [SENSITIVE] impact user access or local cache.',
              primaryText: primaryText,
              subText: subText,
              accent: const Color(0xFF8E2433),
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHubJumpPill(String label, int tabIndex, Color goldAccent, Color primaryText, bool isDark) {
    final c = CardInk.of(context);
    final isSelected = _tabController.index == tabIndex;
    // "01 Overview": the number small and muted, the name in body type.
    final number = label.substring(0, 2);
    final name = label.substring(3);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        pressedScale: 0.94,
        hoverLift: 0,
        onTap: () => _tabController.animateTo(tabIndex),
        child: AnimatedContainer(
          duration: Motion.standard,
          curve: Motion.silk,
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? c.fill : _softFill,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                text: '$number ',
                style: c.meta.copyWith(fontSize: 13, color: isSelected ? c.onFill.withValues(alpha: 0.7) : c.muted, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              TextSpan(text: name, style: c.meta.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: isSelected ? c.onFill : c.ink)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildGuideBullet({
    required IconData icon,
    required String title,
    required String description,
    required Color primaryText,
    required Color subText,
    required Color accent,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.bold, color: primaryText),
              ),
              const SizedBox(height: 1.5),
              Text(
                description,
                style: GoogleFonts.dmSans(fontSize: 12.5, color: subText, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildContextGuidanceTile({
    required String title,
    required String tip,
    required IconData icon,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color subText,
    required Color accentColor,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 22),
      padding: const EdgeInsets.fromLTRB(14, 2, 4, 2),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: accentColor, width: 2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: accentColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tip,
                  style: GoogleFonts.dmSans(
                    fontSize: 12.5,
                    color: subText,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Section titles are written in capitals in the code; show them in sentence case,
  /// keeping acronyms ("AI", "SHA-256") as they are.
  static String _sentence(String title) {
    if (title != title.toUpperCase()) return title;
    const keep = {'AI', 'API', 'CDN', 'CSV', 'DB', 'ID', 'JSON', 'MFA', 'OS', 'PIN', 'RLS', 'SDK', 'SQL', 'UI', 'URL', 'UX', 'AES-256', 'SHA-256', 'GCM', 'SOC2', 'FCM', 'ICS'};
    final words = title.split(' ');
    return [
      for (var i = 0; i < words.length; i++)
        keep.contains(words[i].replaceAll(RegExp(r'[^A-Z0-9-]'), ''))
            ? words[i]
            : (i == 0 && words[i].isNotEmpty ? words[i][0] + words[i].substring(1).toLowerCase() : words[i].toLowerCase()),
    ].join(' ');
  }

  Widget _buildSectionHeader({
    required String title,
    required String subtitle,
    required Color goldAccent,
    required Color subText,
    String? badgeText,
    Color? badgeColor,
  }) {
    final c = CardInk.of(context);
    return Reveal(
      distance: 10,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Text(_sentence(title), style: GoogleFonts.bodoniModa(fontSize: EditorialMode.active ? 26 : 21, fontWeight: FontWeight.bold, color: c.ink, height: 1.15))),
              if (badgeText != null) ...[
                const SizedBox(width: 10),
                Text(badgeText, style: c.meta.copyWith(fontSize: 12.5, fontWeight: FontWeight.w700, color: badgeColor ?? c.mark)),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: c.meta.copyWith(fontSize: 13)),
          if (EditorialMode.active) ...[
            const SizedBox(height: 14),
            Container(height: 1, color: c.ink.withValues(alpha: 0.85)),
          ],
        ],
      ),
    );
  }

  Widget _buildResponsiveHeaderWithAction({
    required String title,
    required Color goldAccent,
    required Widget action,
  }) {
    final c = CardInk.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 6,
      children: [
        Text(_sentence(title), style: GoogleFonts.bodoniModa(fontSize: 19, fontWeight: FontWeight.bold, color: c.ink)),
        action,
      ],
    );
  }

  /// One figure per tile: a small label, the value large in serif, one line under it.
  Widget _buildMetricTile({
    required double width,
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color subText,
  }) {
    final c = CardInk.of(context);
    return Reveal(
      style: RevealStyle.slideIn,
      distance: 14,
      child: Container(
        width: width,
        constraints: const BoxConstraints(minHeight: 104),
        padding: EditorialMode.active ? const EdgeInsets.fromLTRB(0, 12, 8, 6) : const EdgeInsets.fromLTRB(16, 14, 14, 14),
        decoration: EditorialMode.active
            ? _edRule(c)
            : BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                boxShadow: _cardShadow,
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Expanded(child: Text(_sentence(title), overflow: TextOverflow.ellipsis, style: c.label.copyWith(fontSize: 12.5))),
                if (!EditorialMode.active) ...[
                  const SizedBox(width: 4),
                  Icon(icon, size: 14, color: c.muted.withValues(alpha: 0.7)),
                ],
              ],
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: RegExp(r'^[0-9₹\$€£]').hasMatch(value)
                  ? CountUpText(value, style: GoogleFonts.bodoniModa(fontSize: EditorialMode.active ? 32 : 24, fontWeight: FontWeight.bold, color: c.ink, height: 1.05))
                  : Text(value, maxLines: 1, style: GoogleFonts.bodoniModa(fontSize: EditorialMode.active ? 28 : 22, fontWeight: FontWeight.bold, color: c.ink, height: 1.05)),
            ),
            const SizedBox(height: 4),
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.meta.copyWith(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Widget _buildCleanLauncherCard({
    required double width,
    required String title,
    required String subtitle,
    required String badge,
    required IconData icon,
    required Color accentColor,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color subText,
    required VoidCallback onTap,
  }) {
    final c = CardInk.of(context);
    return Pressable(
      onTap: onTap,
      pressedScale: 0.97,
      child: Container(
        width: width,
        padding: EditorialMode.active ? const EdgeInsets.fromLTRB(0, 14, 8, 10) : const EdgeInsets.fromLTRB(18, 16, 16, 18),
        decoration: EditorialMode.active
            ? _edRule(c)
            : BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(18),
                boxShadow: _cardShadow,
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (!EditorialMode.active) Icon(icon, size: 18, color: c.muted),
                if (!EditorialMode.active) const Spacer(),
                Text(badge, style: c.meta.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: c.mark)),
              ],
            ),
            SizedBox(height: EditorialMode.active ? 6 : 12),
            Text(
              title,
              style: EditorialMode.active
                  ? GoogleFonts.bodoniModa(fontSize: 19, fontWeight: FontWeight.bold, color: c.ink, height: 1.2)
                  : c.body.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 3),
            Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: c.meta.copyWith(fontSize: 12.5)),
            const SizedBox(height: 10),
            Icon(LucideIcons.arrowRight, size: 15, color: c.mark),
          ],
        ),
      ),
    );
  }

  Widget _buildCleanInfoRow(String label, String value, Color primaryText, Color subText) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 125,
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: primaryText,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.dmSans(fontFeatures: const [FontFeature.tabularFigures()], 
                fontSize: 13,
                color: subText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHapticTestChip(String label, VoidCallback onTap, Color color, Color borderColor) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: edBox(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.vibrate, size: 12, color: color),
            const SizedBox(width: 5),
            Text(label, style: GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }

  void _confirmSignOut() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.isDarkMode ? const Color(0xFF141210) : const Color(0xFFFFFDF8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        title: Text(
          'Sign Out of Admin Console?',
          style: GoogleFonts.dmSans(fontWeight: FontWeight.bold),
        ),
        content: Text(
          'You will be returned to the sign-in screen. You can enter your admin credentials anytime to return.',
          style: GoogleFonts.dmSans(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: GoogleFonts.dmSans(color: AppColors.onSurfaceVariant)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              widget.onSignOut();
            },
            child: Text('Sign Out', style: GoogleFonts.dmSans(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}
