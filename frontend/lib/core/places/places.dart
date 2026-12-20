import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/local_store.dart';
import '../state/sanctuary_state.dart';
import '../utils/date_labels.dart';
import '../widgets/app_toast_engine.dart';

/// A spot the person saved: home, the gym, church, the market in town.
class SavedPlace {
  final String id;
  final String name;
  final String emoji;
  final double lat;
  final double lng;

  /// Metres. Android needs at least ~80 m to be reliable; a town can be 2–5 km.
  final double radius;
  final String address;

  const SavedPlace({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    this.emoji = '📍',
    this.radius = 150,
    this.address = '',
  });

  SavedPlace copyWith({String? name, String? emoji, double? lat, double? lng, double? radius, String? address}) => SavedPlace(
        id: id,
        name: name ?? this.name,
        emoji: emoji ?? this.emoji,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        radius: radius ?? this.radius,
        address: address ?? this.address,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'emoji': emoji, 'lat': lat, 'lng': lng, 'radius': radius, 'address': address};

  factory SavedPlace.fromJson(Map<String, dynamic> j) => SavedPlace(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'Place',
        emoji: j['emoji'] as String? ?? '📍',
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        radius: (j['radius'] as num?)?.toDouble() ?? 150,
        address: j['address'] as String? ?? '',
      );
}

enum PlaceTrigger { arrive, leave, stay }

extension PlaceTriggerLabel on PlaceTrigger {
  String get label => switch (this) {
        PlaceTrigger.arrive => 'When I arrive',
        PlaceTrigger.leave => 'When I leave',
        PlaceTrigger.stay => 'When I stay a while',
      };
}

/// What a rule is about.
enum PlaceLink { task, habit, shopping, note, custom }

extension PlaceLinkLabel on PlaceLink {
  String get label => switch (this) {
        PlaceLink.task => 'A task',
        PlaceLink.habit => 'A habit',
        PlaceLink.shopping => 'My shopping list',
        PlaceLink.note => 'A note',
        PlaceLink.custom => 'Just a message',
      };

  /// Screen a tap on the notification opens.
  String get target => switch (this) {
        PlaceLink.task => 'tasks',
        PlaceLink.habit => 'habits',
        PlaceLink.shopping => 'shopping',
        PlaceLink.note => 'notes',
        PlaceLink.custom => 'tasks',
      };
}

/// "At the gym, when I stay 10 minutes, tick off my Workout habit and say so."
class PlaceRule {
  final String id;
  final String placeId;
  final PlaceTrigger trigger;
  final int dwellMinutes;
  final PlaceLink link;

  /// Task, habit or note id. For shopping: a store name to filter by, or empty for the whole list.
  final String linkId;

  /// The person's own words; shown (and spoken) instead of the generated line when set.
  final String message;

  /// Tick the task or habit off automatically when the rule fires.
  final bool autoComplete;
  final bool speak;

  /// Words to say; empty means the notification's line is read out.
  final String speech;

  /// '' = the app's notification sound, 'none', a built-in preset id, or 'custom'.
  final String sound;
  final String soundPath;
  final String soundName;

  /// Play sound and voice even when the phone is on silent or vibrate.
  final bool ignoreSilent;
  final int cooldownMinutes;

  /// Weekdays (1 = Monday … 7 = Sunday); empty = every day.
  final List<int> days;

  /// Active hours as minutes after midnight; -1 = all day.
  final int startMinute;
  final int endMinute;
  final bool enabled;

  const PlaceRule({
    required this.id,
    required this.placeId,
    this.trigger = PlaceTrigger.arrive,
    this.dwellMinutes = 5,
    this.link = PlaceLink.custom,
    this.linkId = '',
    this.message = '',
    this.autoComplete = false,
    this.speak = true,
    this.speech = '',
    this.sound = '',
    this.soundPath = '',
    this.soundName = '',
    this.ignoreSilent = false,
    this.cooldownMinutes = 120,
    this.days = const [],
    this.startMinute = -1,
    this.endMinute = -1,
    this.enabled = true,
  });

  PlaceRule copyWith({
    String? placeId,
    PlaceTrigger? trigger,
    int? dwellMinutes,
    PlaceLink? link,
    String? linkId,
    String? message,
    bool? autoComplete,
    bool? speak,
    String? speech,
    String? sound,
    String? soundPath,
    String? soundName,
    bool? ignoreSilent,
    int? cooldownMinutes,
    List<int>? days,
    int? startMinute,
    int? endMinute,
    bool? enabled,
  }) =>
      PlaceRule(
        id: id,
        placeId: placeId ?? this.placeId,
        trigger: trigger ?? this.trigger,
        dwellMinutes: dwellMinutes ?? this.dwellMinutes,
        link: link ?? this.link,
        linkId: linkId ?? this.linkId,
        message: message ?? this.message,
        autoComplete: autoComplete ?? this.autoComplete,
        speak: speak ?? this.speak,
        speech: speech ?? this.speech,
        sound: sound ?? this.sound,
        soundPath: soundPath ?? this.soundPath,
        soundName: soundName ?? this.soundName,
        ignoreSilent: ignoreSilent ?? this.ignoreSilent,
        cooldownMinutes: cooldownMinutes ?? this.cooldownMinutes,
        days: days ?? this.days,
        startMinute: startMinute ?? this.startMinute,
        endMinute: endMinute ?? this.endMinute,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'placeId': placeId,
        'trigger': trigger.name,
        'dwellMinutes': dwellMinutes,
        'link': link.name,
        'linkId': linkId,
        'message': message,
        'autoComplete': autoComplete,
        'speak': speak,
        'speech': speech,
        'sound': sound,
        'soundPath': soundPath,
        'soundName': soundName,
        'ignoreSilent': ignoreSilent,
        'cooldownMinutes': cooldownMinutes,
        'days': days,
        'startMinute': startMinute,
        'endMinute': endMinute,
        'enabled': enabled,
      };

  factory PlaceRule.fromJson(Map<String, dynamic> j) => PlaceRule(
        id: j['id'] as String,
        placeId: j['placeId'] as String? ?? '',
        trigger: PlaceTrigger.values.firstWhere((t) => t.name == j['trigger'], orElse: () => PlaceTrigger.arrive),
        dwellMinutes: j['dwellMinutes'] as int? ?? 5,
        link: PlaceLink.values.firstWhere((l) => l.name == j['link'], orElse: () => PlaceLink.custom),
        linkId: j['linkId'] as String? ?? '',
        message: j['message'] as String? ?? '',
        autoComplete: j['autoComplete'] as bool? ?? false,
        speak: j['speak'] as bool? ?? true,
        speech: j['speech'] as String? ?? '',
        sound: j['sound'] as String? ?? '',
        soundPath: j['soundPath'] as String? ?? '',
        soundName: j['soundName'] as String? ?? '',
        ignoreSilent: j['ignoreSilent'] as bool? ?? false,
        cooldownMinutes: j['cooldownMinutes'] as int? ?? 120,
        days: [for (final d in (j['days'] as List? ?? const [])) (d as num).toInt()],
        startMinute: j['startMinute'] as int? ?? -1,
        endMinute: j['endMinute'] as int? ?? -1,
        enabled: j['enabled'] as bool? ?? true,
      );
}

/// How reminders sound when spoken.
class PlaceVoice {
  final String name;
  final double rate;
  final double pitch;
  const PlaceVoice({this.name = '', this.rate = 1.0, this.pitch = 1.0});

  Map<String, dynamic> toJson() => {'name': name, 'rate': rate, 'pitch': pitch};
  factory PlaceVoice.fromJson(Map<String, dynamic>? j) => PlaceVoice(
        name: j?['name'] as String? ?? '',
        rate: (j?['rate'] as num?)?.toDouble() ?? 1.0,
        pitch: (j?['pitch'] as num?)?.toDouble() ?? 1.0,
      );
}

class SavedPlacesNotifier extends PersistedListNotifier<SavedPlace> {
  SavedPlacesNotifier() : super('places', SavedPlace.fromJson, () => const []);

  @override
  Map<String, dynamic> encode(SavedPlace item) => item.toJson();

  SavedPlace add(SavedPlace p) {
    state = [...state, p];
    return p;
  }

  void update(SavedPlace p) => state = [for (final e in state) e.id == p.id ? p : e];
  void remove(String id) => state = state.where((e) => e.id != id).toList();
}

class PlaceRulesNotifier extends PersistedListNotifier<PlaceRule> {
  PlaceRulesNotifier() : super('placeRules', PlaceRule.fromJson, () => const []);

  @override
  Map<String, dynamic> encode(PlaceRule item) => item.toJson();

  void upsert(PlaceRule r) {
    final exists = state.any((e) => e.id == r.id);
    state = exists ? [for (final e in state) e.id == r.id ? r : e] : [...state, r];
  }

  void remove(String id) => state = state.where((e) => e.id != id).toList();
  void removeForPlace(String placeId) => state = state.where((e) => e.placeId != placeId).toList();
  void setEnabled(String id, bool on) => edit(id, (r) => r.copyWith(enabled: on));
}

class PlaceVoiceNotifier extends StateNotifier<PlaceVoice> {
  PlaceVoiceNotifier() : super(PlaceVoice.fromJson(LocalStore().readMap('placeVoice')));

  void set(PlaceVoice v) {
    state = v;
    LocalStore().writeMap('placeVoice', v.toJson());
  }
}

final savedPlacesProvider = StateNotifierProvider<SavedPlacesNotifier, List<SavedPlace>>((ref) => SavedPlacesNotifier());
final placeRulesProvider = StateNotifierProvider<PlaceRulesNotifier, List<PlaceRule>>((ref) => PlaceRulesNotifier());
final placeVoiceProvider = StateNotifierProvider<PlaceVoiceNotifier, PlaceVoice>((ref) => PlaceVoiceNotifier());

/// Location permission as the Places screen needs to explain it.
class PlacePermissions {
  /// Precise location is allowed (geofences need it).
  final bool location;

  /// Only "Approximate" was allowed.
  final bool approximate;
  final bool background;

  /// Location is switched on for the whole phone.
  final bool locationOn;

  /// How the last request was answered: granted, asked, settings (sent to the app's
  /// settings page) or needsLocation.
  final String how;

  const PlacePermissions({this.location = false, this.approximate = false, this.background = false, this.locationOn = true, this.how = ''});

  factory PlacePermissions.fromMap(Map? m) => PlacePermissions(
        location: m?['location'] == true,
        approximate: m?['approximate'] == true,
        background: m?['background'] == true,
        locationOn: m?['locationOn'] != false,
        how: m?['how'] as String? ?? '',
      );

  bool get ready => location && background && locationOn;
}

class PlaceHit {
  final String name;
  final String label;
  final double lat;
  final double lng;
  const PlaceHit(this.name, this.label, this.lat, this.lng);
}

class PhoneVoice {
  final String name;
  final String language;
  final String locale;
  final int quality;
  final bool network;
  const PhoneVoice(this.name, this.language, this.locale, this.quality, this.network);
}

/// Talks to Android's side of place reminders (`PlacesChannel.kt`).
class PlacesBridge {
  PlacesBridge._();
  static const _ch = MethodChannel('notteodo/places');

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<T?> _call<T>(String method, [Map<String, dynamic>? args]) async {
    if (!supported) return null;
    try {
      return await _ch.invokeMethod<T>(method, args);
    } catch (e) {
      debugPrint('places.$method failed: $e');
      return null;
    }
  }

  static void onArrival(VoidCallback handler) {
    if (!supported) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'arrival') handler();
    });
  }

  static Future<PlacePermissions> permissions() async => PlacePermissions.fromMap(await _call<Map>('permissions'));

  // Each request completes after the person answers the prompt.
  static Future<PlacePermissions> requestLocation() async => PlacePermissions.fromMap(await _call<Map>('requestLocation'));
  static Future<PlacePermissions> requestBackground() async => PlacePermissions.fromMap(await _call<Map>('requestBackground'));
  static Future<PlacePermissions> turnOnLocation() async => PlacePermissions.fromMap(await _call<Map>('turnOnLocation'));
  static Future<void> openAppSettings() => _call('openAppSettings');

  /// Walks every step in one go: location switched on, then precise location, then
  /// "Allow all the time". Stops at a step the person declines, or when Android sends
  /// them to Settings (the page refreshes when they come back).
  static Future<PlacePermissions> enableAll() async {
    var p = await permissions();
    if (!p.locationOn) {
      p = await turnOnLocation();
      if (!p.locationOn) return p;
    }
    if (!p.location) {
      p = await requestLocation();
      if (!p.location || p.how == 'settings') return p;
    }
    if (!p.background) p = await requestBackground();
    return p;
  }

  static Future<({double lat, double lng, double accuracy})?> currentLocation() async {
    final m = await _call<Map>('currentLocation');
    if (m == null) return null;
    return (lat: (m['lat'] as num).toDouble(), lng: (m['lng'] as num).toDouble(), accuracy: (m['accuracy'] as num).toDouble());
  }

  static Future<List<PlaceHit>> search(String query) async {
    final list = await _call<List>('search', {'query': query});
    return [
      for (final e in list ?? const [])
        PlaceHit(e['name'] as String? ?? query, e['label'] as String? ?? '', (e['lat'] as num).toDouble(), (e['lng'] as num).toDouble()),
    ];
  }

  static Future<String?> reverse(double lat, double lng) => _call<String>('reverse', {'lat': lat, 'lng': lng});

  static Future<int> sync(List<Map<String, dynamic>> rules, PlaceVoice voice) async =>
      await _call<int>('sync', {'rules': jsonEncode(rules), 'voice': jsonEncode(voice.toJson())}) ?? 0;

  static Future<List<Map<String, dynamic>>> drainArrivals() async {
    final raw = await _call<String>('drainArrivals');
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [for (final e in jsonDecode(raw) as List) (e as Map).cast<String, dynamic>()];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> test(Map<String, dynamic> nativeRule) => _call('test', {'rule': jsonEncode(nativeRule)});

  static Future<void> speak(String text, PlaceVoice v) => _call('speak', {'text': text, 'voice': v.name, 'rate': v.rate, 'pitch': v.pitch});

  static Future<List<PhoneVoice>> voices() async {
    final list = await _call<List>('voices');
    return [
      for (final e in list ?? const [])
        PhoneVoice(e['name'] as String, e['language'] as String? ?? '', e['locale'] as String? ?? '', (e['quality'] as num?)?.toInt() ?? 0, e['network'] == true),
    ];
  }

  static Future<void> installVoices() => _call('installVoices');

  static Future<String?> importSound(String path) => _call<String>('importSound', {'path': path});
}

/// Builds the plain copy of a rule that Android keeps, with today's words filled in.
class PlaceRuleCompiler {
  final List<SavedPlace> places;
  final List<TaskItem> tasks;
  final List<HabitItem> habits;
  final List<ShoppingItem> shopping;
  final List<NoteItem> notes;
  final DateTime now;

  PlaceRuleCompiler({required this.places, required this.tasks, required this.habits, required this.shopping, required this.notes, DateTime? now})
      : now = now ?? DateTime.now();

  SavedPlace? placeOf(PlaceRule r) => places.where((p) => p.id == r.placeId).firstOrNull;

  /// Unbought items for a shopping rule: those for this store, or the whole list.
  List<ShoppingItem> shoppingFor(PlaceRule r) {
    final open = shopping.where((i) => !i.checked).toList();
    final store = r.linkId.trim().toLowerCase();
    if (store.isEmpty) return open;
    return open.where((i) => i.store.toLowerCase().contains(store)).toList();
  }

  /// The words shown, or null when there is nothing to remind about (done task, empty list).
  ({String title, String message})? words(PlaceRule r) {
    final place = placeOf(r);
    if (place == null) return null;
    final at = switch (r.trigger) {
      PlaceTrigger.arrive => 'You’re at ${place.name}',
      PlaceTrigger.leave => 'Leaving ${place.name}',
      PlaceTrigger.stay => 'At ${place.name}',
    };
    switch (r.link) {
      case PlaceLink.task:
        final t = tasks.where((t) => t.id == r.linkId).firstOrNull;
        if (t == null || t.completed) return null;
        return (title: r.message.isNotEmpty ? r.message : t.title, message: r.autoComplete ? '$at · marked done for you' : '$at · ${t.title}');
      case PlaceLink.habit:
        final h = habits.where((h) => h.id == r.linkId).firstOrNull;
        if (h == null) return null;
        return (title: r.message.isNotEmpty ? r.message : h.title, message: r.autoComplete ? '$at · ticked off for today' : '$at · time for ${h.title}');
      case PlaceLink.shopping:
        final items = shoppingFor(r);
        if (items.isEmpty) return null;
        final names = items.take(8).map((i) => i.quantity > 1 ? '${i.name} ×${i.quantity}' : i.name).join(', ');
        final more = items.length > 8 ? ' and ${items.length - 8} more' : '';
        return (title: r.message.isNotEmpty ? r.message : '$at · ${items.length} to buy', message: 'Pick up: $names$more');
      case PlaceLink.note:
        final n = notes.where((n) => n.id == r.linkId).firstOrNull;
        if (n == null) return null;
        final body = n.body.trim();
        return (title: r.message.isNotEmpty ? r.message : n.title, message: body.isEmpty ? at : (body.length > 160 ? '${body.substring(0, 160)}…' : body));
      case PlaceLink.custom:
        return (title: r.message.isNotEmpty ? r.message : at, message: r.message.isNotEmpty ? at : 'Reminder for ${place.name}');
    }
  }

  /// What is read aloud.
  String speechFor(PlaceRule r, ({String title, String message}) w) {
    if (r.speech.trim().isNotEmpty) return r.speech.trim();
    final place = placeOf(r)?.name ?? '';
    return switch (r.link) {
      PlaceLink.shopping => 'You are near $place. ${w.message.replaceFirst('Pick up:', 'Remember to pick up')}.',
      PlaceLink.task when r.autoComplete => 'You made it to $place. ${w.title} is marked done.',
      PlaceLink.habit when r.autoComplete => 'Nice, you are at $place. ${w.title} is ticked off for today.',
      PlaceLink.task || PlaceLink.habit => 'You are at $place. Remember: ${w.title}.',
      _ => '${w.title}. ${w.message}.',
    };
  }

  Map<String, dynamic>? compile(PlaceRule r) {
    if (!r.enabled) return null;
    final place = placeOf(r);
    final w = words(r);
    if (place == null || w == null) return null;
    // A habit already done today stays quiet until tomorrow.
    if (r.link == PlaceLink.habit && habits.any((h) => h.id == r.linkId && h.isDoneOn(now))) {
      return {..._base(r, place, w), 'skipOn': DateLabels.dayKey(now)};
    }
    return _base(r, place, w);
  }

  Map<String, dynamic> _base(PlaceRule r, SavedPlace place, ({String title, String message}) w) => {
        'id': r.id,
        'placeId': place.id,
        'place': place.name,
        'lat': place.lat,
        'lng': place.lng,
        'radius': place.radius,
        'trigger': r.trigger.name,
        'dwellMinutes': r.dwellMinutes,
        'title': w.title,
        'message': w.message,
        'speak': r.speak,
        'speech': speechFor(r, w),
        'sound': r.sound == 'custom' ? 'custom' : r.sound,
        'soundPath': r.sound == 'custom' ? r.soundPath : '',
        'ignoreSilent': r.ignoreSilent,
        'cooldownMinutes': r.cooldownMinutes,
        'days': r.days,
        'startMinute': r.startMinute,
        'endMinute': r.endMinute,
        'linkKind': r.link.name,
        'autoComplete': r.autoComplete,
        'target': r.link.target,
        'enabled': true,
      };
}

/// Keeps Android's geofences in step with the rules and the lists they mention, and
/// applies arrivals (auto-ticks, "Mark done") that happened while the app was closed.
class PlacesHost extends ConsumerStatefulWidget {
  final Widget child;
  const PlacesHost({super.key, required this.child});

  @override
  ConsumerState<PlacesHost> createState() => _PlacesHostState();
}

class _PlacesHostState extends ConsumerState<PlacesHost> with WidgetsBindingObserver {
  Timer? _debounce;
  Timer? _firstArrivals;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PlacesBridge.onArrival(_applyArrivals);
    _scheduleSync(const Duration(seconds: 3));
    // A timer (not Future.delayed) so closing the app shell cancels it.
    _firstArrivals = Timer(const Duration(seconds: 2), _applyArrivals);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _firstArrivals?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _applyArrivals();
      // A new day can wake a habit rule that was quiet yesterday.
      _scheduleSync(const Duration(seconds: 1));
    }
  }

  void _scheduleSync([Duration after = const Duration(milliseconds: 800)]) {
    _debounce?.cancel();
    _debounce = Timer(after, _sync);
  }

  PlaceRuleCompiler _compiler() => PlaceRuleCompiler(
        places: ref.read(savedPlacesProvider),
        tasks: ref.read(tasksProvider),
        habits: ref.read(habitsProvider),
        shopping: ref.read(shoppingProvider),
        notes: ref.read(notesProvider),
      );

  Future<void> _sync() async {
    if (!mounted || !PlacesBridge.supported) return;
    final c = _compiler();
    final compiled = [for (final r in ref.read(placeRulesProvider)) c.compile(r)].whereType<Map<String, dynamic>>().toList();
    await PlacesBridge.sync(compiled, ref.read(placeVoiceProvider));
  }

  Future<void> _applyArrivals() async {
    if (!mounted) return;
    final arrivals = await PlacesBridge.drainArrivals();
    if (arrivals.isEmpty || !mounted) return;
    final rules = {for (final r in ref.read(placeRulesProvider)) r.id: r};
    final done = <String>[];
    for (final a in arrivals) {
      final r = rules[a['ruleId']];
      if (r == null) continue;
      final tick = a['kind'] == 'markDone' || r.autoComplete;
      if (!tick) continue;
      final when = DateTime.fromMillisecondsSinceEpoch((a['at'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch);
      switch (r.link) {
        case PlaceLink.task:
          final t = ref.read(tasksProvider).where((t) => t.id == r.linkId).firstOrNull;
          if (t != null && !t.completed) {
            ref.read(tasksProvider.notifier).toggleTask(t.id);
            done.add(t.title);
          }
        case PlaceLink.habit:
          final h = ref.read(habitsProvider).where((h) => h.id == r.linkId).firstOrNull;
          if (h != null && !h.isDoneOn(when)) {
            final n = ref.read(habitsProvider.notifier);
            if (h.isCounted) {
              n.bump(h.id, on: when);
            } else {
              n.toggleHabit(h.id, on: when);
            }
            done.add(h.title);
          }
        default:
          break;
      }
    }
    if (done.isNotEmpty) {
      AppToastEngine().notify(
        title: done.length == 1 ? 'Done at your place' : '${done.length} things done at your places',
        message: done.join(', '),
        type: ToastType.success,
      );
    }
    _scheduleSync();
  }

  @override
  Widget build(BuildContext context) {
    // Anything a rule mentions changes the words Android shows, so re-sync.
    ref.listen(placeRulesProvider, (_, __) => _scheduleSync());
    ref.listen(savedPlacesProvider, (_, __) => _scheduleSync());
    ref.listen(placeVoiceProvider, (_, __) => _scheduleSync());
    ref.listen(tasksProvider, (_, __) => _scheduleSync(const Duration(seconds: 2)));
    ref.listen(habitsProvider, (_, __) => _scheduleSync(const Duration(seconds: 2)));
    ref.listen(shoppingProvider, (_, __) => _scheduleSync(const Duration(seconds: 2)));
    return widget.child;
  }
}
