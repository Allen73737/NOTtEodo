import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/dual_kit.dart';
import '../../../core/places/place_search.dart';
import '../../../core/places/places.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/systems/aesthetic_audio_service.dart';
import '../../../core/widgets/app_toast_engine.dart';

/// Places & automations: saved spots, and what happens when you arrive, leave or stay.
class PlacesPage extends ConsumerStatefulWidget {
  const PlacesPage({super.key});

  @override
  ConsumerState<PlacesPage> createState() => _PlacesPageState();
}

class _PlacesPageState extends ConsumerState<PlacesPage> with WidgetsBindingObserver {
  PlacePermissions _perm = const PlacePermissions();
  bool _asking = false;

  /// Shown after Android sent the person to Settings instead of asking in the app.
  String? _hint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the system's permission page.
    if (state == AppLifecycleState.resumed) _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final p = await PlacesBridge.permissions();
    if (!mounted) return;
    setState(() {
      _perm = p;
      if (p.ready) _hint = null;
    });
  }

  /// One tap walks through every step Android needs: location on, precise location,
  /// then "Allow all the time" — after showing a prominent disclosure first.
  Future<void> _askPermission() async {
    if (_asking) return;
    if (!_perm.location || !_perm.background) {
      final accepted = await _showLocationDisclosure(context, includeBackground: true);
      if (!accepted || !mounted) return;
    }
    setState(() => _asking = true);
    final p = await PlacesBridge.enableAll();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _perm = p;
      _hint = p.ready
          ? null
          : p.how == 'settings'
              ? 'Android opened NOTtEodo’s settings. Tap Permissions › Location, choose “Allow all the time” and turn on “Use precise location”, then come back.'
              : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ed = Dx.of(context);
    final places = ref.watch(savedPlacesProvider);
    final rules = ref.watch(placeRulesProvider);
    final voice = ref.watch(placeVoiceProvider);
    final active = rules.where((r) => r.enabled).length;

    return DualPage(
      kicker: 'Automations',
      title: 'Places',
      standfirst: PlacesBridge.supported
          ? 'Get reminded, spoken to, and have things ticked off when you reach a place, even with the app closed.'
          : 'Place reminders work on the Android app.',
      actionLabel: 'Add a place',
      onAction: () => _addPlace(context),
      children: [
            if (PlacesBridge.supported && !_perm.ready)
              _PermissionCard(perm: _perm, busy: _asking, hint: _hint, onAsk: _askPermission, onSettings: PlacesBridge.openAppSettings),
            DualSection('Your places', count: places.length, children: [
            if (places.isEmpty)
              const DualEmpty(
                title: 'No places yet',
                message: 'Save home, the gym, church or the market in town, then add what should happen there.',
              ),
            for (final p in places)
              DualEntry(
                id: 'place-${p.id}',
                leading: p.emoji,
                title: p.name,
                meta: '${_radiusLabel(p.radius)} · ${_count(rules.where((r) => r.placeId == p.id).length, 'reminder')}'
                    '${p.address.isEmpty ? '' : '\n${p.address}'}',
                trailing: '→',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaceDetailPage(placeId: p.id))),
              ),
            ]),
            DualSection('Voice', children: [
            DualEntry(
              id: 'place-voice',
              leading: '🗣',
              title: 'Spoken reminders',
              meta: '${voice.name.isEmpty ? 'Phone’s default voice' : voice.name} · speed ${voice.rate.toStringAsFixed(1)} · pitch ${voice.pitch.toStringAsFixed(1)}',
              trailing: '→',
              onTap: () => showVoiceSheet(context),
            ),
            ]),
            DualSection('How it works', children: [
            Text(
              '$active ${active == 1 ? 'rule is' : 'rules are'} watching. Android checks your location in the background '
              'without draining the battery, usually within a minute of arriving. On silent or vibrate, sound and voice stay '
              'quiet unless a rule says otherwise. If location is switched off, a notification tells you reminders are paused; '
              'when it is back on, they restart and you get the arrival reminders for where you are. Places are kept on this phone and backed up encrypted with your data.',
              style: ed.meta,
            ),
            ]),
      ],
    );
  }

  Future<void> _addPlace(BuildContext context) async {
    final place = await showPlaceSheet(context);
    if (place == null || !context.mounted) return;
    ref.read(savedPlacesProvider.notifier).add(place);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaceDetailPage(placeId: place.id)));
  }
}

String _radiusLabel(double m) => m >= 1000 ? '${(m / 1000).toStringAsFixed(m % 1000 == 0 ? 0 : 1)} km around' : '${m.round()} m around';
String _count(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

/// Plain page chrome with a back arrow, matching Settings.
class _PlainScaffold extends StatelessWidget {
  final Widget child;
  const _PlainScaffold({required this.child});

  @override
  Widget build(BuildContext context) {
    final ed = Dx.of(context);
    return Scaffold(
      backgroundColor: ed.paper,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: 'Back',
                icon: Icon(Icons.arrow_back, color: ed.ink),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

/// Prominent in-app disclosure required by Google Play before requesting foreground
/// or background location permission.
Future<bool> _showLocationDisclosure(BuildContext context, {required bool includeBackground}) async {
  final ed = Dx.of(context);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: ed.paper,
      title: Text(includeBackground ? 'Allow location access' : 'Use your location', style: ed.title.copyWith(fontSize: 20)),
      content: Text(
        includeBackground
            ? 'NOTtEodo collects location data to enable place-based reminders and geofenced habit/task triggers '
                'even when the app is closed or not in use.\n\n'
                '• Where you go is evaluated on this device using Android geofencing and is not sent to our servers.\n'
                '• When you search for a place by name or nearby category, your search text and a rounded area '
                '(about 1 km) are sent to OpenStreetMap (photon.komoot.io / overpass-api.de).\n'
                '• You can disable or remove location access at any time in Android Settings.'
            : 'NOTtEodo accesses your location while you use this screen to pin your current place and list nearby spots.\n\n'
                '• Saved places are kept on this device.\n'
                '• When searching nearby categories, a rounded area (about 1 km) is sent to OpenStreetMap.',
        style: ed.body.copyWith(fontSize: 13.5, height: 1.45),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
      ],
    ),
  );
  return result == true;
}

class _PermissionCard extends StatelessWidget {
  final PlacePermissions perm;
  final bool busy;
  final String? hint;
  final VoidCallback onAsk;
  final VoidCallback onSettings;
  const _PermissionCard({required this.perm, required this.busy, required this.hint, required this.onAsk, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    final ed = Dx.of(context);
    final (String step, String why, String action) = !perm.locationOn
        ? ('Location is switched off', 'Reminders are paused. Android hides your position from every app while location is off, cell towers included. Turn it on and they start again by themselves.', 'Turn on location')
        : perm.approximate
            ? ('Precise location is off', 'Only “Approximate” is allowed, which is too rough to tell one shop from the next. Allow precise location.', 'Allow precise location')
            : !perm.location
                ? ('Allow location', 'NOTtEodo needs your location to know when you reach a saved place.', 'Allow location')
                : ('One more step: “Allow all the time”', 'So reminders work while the app is closed. Android shows its location page; pick “Allow all the time”.', 'Allow all the time');
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(border: Border.all(color: ed.accent.withValues(alpha: 0.6)), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(step, style: ed.entry),
          const SizedBox(height: 6),
          Text('$why Where you go is checked on this phone and never sent anywhere.', style: ed.meta),
          if (hint != null) ...[const SizedBox(height: 8), Text(hint!, style: ed.meta.copyWith(color: ed.accent))],
          const SizedBox(height: 10),
          Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            DualAction(label: action, primary: true, onTap: busy ? null : onAsk),
            if (busy) ...[const SizedBox(width: 12), const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))],
            const SizedBox(width: 18),
            DualAction(label: 'Open settings', muted: true, onTap: onSettings),
          ]),
        ],
      ),
    );
  }
}

// --- Add / edit a place --------------------------------------------------------

const _placeEmojis = ['📍', '🏠', '🏢', '🏋️', '⛪', '🛒', '🏪', '🏫', '🏥', '☕', '🍽️', '🌳', '🚉', '✈️', '👪', '🕌', '🛕'];

/// An emoji to suggest for a kind of place.
String _emojiFor(String kind) {
  final k = kind.toLowerCase();
  for (final c in PlaceSearch.categories) {
    if (k == c.label.toLowerCase()) return c.emoji;
  }
  if (k.contains('church') || k.contains('worship')) return '⛪';
  if (k.contains('gym') || k.contains('sport')) return '🏋️';
  if (k.contains('restaurant')) return '🍽️';
  if (k.contains('mall') || k.contains('shop')) return '🏪';
  if (k.contains('college') || k.contains('university')) return '🏫';
  if (k.contains('clinic')) return '🏥';
  if (k.contains('bus')) return '🚉';
  return '📍';
}

/// Sheet to create or edit a place: where I am now, a search by name, places of a kind
/// nearby, or a Google Maps link; then a radius. [sharedText] is something shared from
/// Google Maps, opened straight away.
Future<SavedPlace?> showPlaceSheet(BuildContext context, {SavedPlace? editing, String? sharedText}) {
  final ed = Dx.of(context);
  return showModalBottomSheet<SavedPlace>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ed.paper,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _PlaceSheet(editing: editing, sharedText: sharedText),
  );
}

class _PlaceSheet extends StatefulWidget {
  final SavedPlace? editing;
  final String? sharedText;
  const _PlaceSheet({this.editing, this.sharedText});

  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  late final _name = TextEditingController(text: widget.editing?.name ?? '');
  final _query = TextEditingController();
  final _search = PlaceSearch();
  late String _emoji = widget.editing?.emoji ?? '📍';
  late double? _lat = widget.editing?.lat;
  late double? _lng = widget.editing?.lng;
  late String _address = widget.editing?.address ?? '';
  late double _radius = widget.editing?.radius ?? 150;
  List<FoundPlace> _hits = const [];
  String? _category;
  bool _busy = false;
  String? _note;
  Timer? _typing;
  int _seq = 0;

  /// Where the person is, used to list places nearest first.
  ({double lat, double lng})? _near;

  @override
  void initState() {
    super.initState();
    _locateQuietly();
    final shared = widget.sharedText;
    if (shared != null && shared.trim().isNotEmpty) {
      _query.text = PlaceSearch.mapsLinkIn(shared) ?? shared.split('\n').first;
      WidgetsBinding.instance.addPostFrameCallback((_) => _run(sharedText: shared));
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _name.dispose();
    _query.dispose();
    super.dispose();
  }

  /// Uses the location only if already allowed: opening the sheet never asks.
  Future<void> _locateQuietly() async {
    final perm = await PlacesBridge.permissions();
    if (!perm.location && !perm.approximate) return;
    final loc = await PlacesBridge.currentLocation();
    if (loc != null && mounted) setState(() => _near = (lat: loc.lat, lng: loc.lng));
  }

  /// Asks for location when needed (after prominent disclosure). Returns where the person is, or null.
  Future<({double lat, double lng, double accuracy})?> _locate() async {
    var perm = await PlacesBridge.permissions();
    if (!perm.location && !perm.approximate) {
      if (!mounted) return null;
      final accepted = await _showLocationDisclosure(context, includeBackground: false);
      if (!accepted || !mounted) return null;
    }
    if (!perm.locationOn) perm = await PlacesBridge.turnOnLocation();
    if (!perm.location && !perm.approximate) perm = await PlacesBridge.requestLocation();
    if (!perm.locationOn || (!perm.location && !perm.approximate)) return null;
    final loc = await PlacesBridge.currentLocation();
    if (loc != null) _near = (lat: loc.lat, lng: loc.lng);
    return loc;
  }

  Future<void> _here() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    final loc = await _locate();
    if (!mounted) return;
    if (loc == null) {
      setState(() {
        _busy = false;
        _note = 'Location is off or not allowed yet. Turn it on, or search for the place instead.';
      });
      return;
    }
    final label = await PlacesBridge.reverse(loc.lat, loc.lng);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _lat = loc.lat;
      _lng = loc.lng;
      _address = label ?? '';
      _hits = const [];
      _note = 'Using where you are now (accurate to about ${loc.accuracy.round()} m).';
    });
  }

  void _onTyping(String text) {
    _typing?.cancel();
    final q = text.trim();
    if (q.length < 3) return;
    _typing = Timer(Duration(milliseconds: PlaceSearch.mapsLinkIn(q) != null ? 50 : 700), _run);
  }

  /// Searches by name, or reads a pasted Google Maps link.
  Future<void> _run({String? sharedText}) async {
    _typing?.cancel();
    final q = _query.text.trim();
    if (q.isEmpty) return;
    final seq = ++_seq;
    setState(() {
      _busy = true;
      _note = null;
      _category = null;
    });
    final link = PlaceSearch.mapsLinkIn(q);
    try {
      if (link != null) {
        final found = await _search.fromMapsLink(link, sharedText: sharedText ?? q);
        if (!mounted || seq != _seq) return;
        if (found == null) {
          setState(() {
            _busy = false;
            _note = 'That link has no pin in it. In Google Maps, open the place itself and share it again.';
          });
          return;
        }
        _choose(found.withDistanceFrom(_near?.lat, _near?.lng), note: 'Pinned from Google Maps.');
        return;
      }
      final hits = await _search.search(q, lat: _near?.lat, lng: _near?.lng);
      if (!mounted || seq != _seq) return;
      setState(() {
        _busy = false;
        _hits = hits;
        if (hits.isEmpty) _note = 'Nothing found. Add the area or town, try “Nearby” below, or find it in Google Maps.';
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _busy = false;
        _note = 'Search needs an internet connection. Try again in a moment, or use where you are now.';
      });
    }
  }

  Future<void> _nearby(PlaceCategory c) async {
    final seq = ++_seq;
    setState(() {
      _busy = true;
      _note = null;
      _category = c.label;
      _hits = const [];
    });
    final loc = _near == null ? await _locate() : null;
    final ({double lat, double lng})? at = _near ?? (loc == null ? null : (lat: loc.lat, lng: loc.lng));
    if (!mounted || seq != _seq) return;
    if (at == null) {
      setState(() {
        _busy = false;
        _note = 'To list places near you, turn on location. You can still search by name.';
      });
      return;
    }
    try {
      final hits = await _search.nearby(c, lat: at.lat, lng: at.lng);
      if (!mounted || seq != _seq) return;
      setState(() {
        _busy = false;
        _hits = hits;
        if (hits.isEmpty) _note = 'No ${c.label.toLowerCase()} with a name found within 4 km. Search by name, or find it in Google Maps.';
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _busy = false;
        _note = 'The nearby list is busy right now. Try again in a moment, or search by name.';
      });
    }
  }

  void _choose(FoundPlace h, {String? note}) {
    setState(() {
      _busy = false;
      _lat = h.lat;
      _lng = h.lng;
      _address = h.address;
      _hits = const [];
      _category = null;
      if (_name.text.trim().isEmpty || widget.sharedText != null) _name.text = h.name;
      if (_emoji == '📍') _emoji = _emojiFor(h.kind);
      _note = note;
    });
  }

  Future<void> _openGoogleMaps() async {
    final q = _query.text.trim().isNotEmpty ? _query.text.trim() : _name.text.trim();
    await launchUrl(PlaceSearch.googleMapsSearch(q, lat: _near?.lat, lng: _near?.lng), mode: LaunchMode.externalApplication);
    if (mounted) {
      setState(() => _note = 'In Google Maps, open the place, tap Share and pick NOTtEodo. Or copy its link and paste it in the search box.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ed = Dx.of(context);
    final ready = _lat != null && _lng != null && _name.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.editing == null ? 'Add a place' : 'Edit place', style: ed.title),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                style: ed.entry,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Name', hintText: 'Gym, Church, Town market…'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in _placeEmojis)
                    ChoiceChip(label: Text(e, style: const TextStyle(fontSize: 18)), selected: _emoji == e, onSelected: (_) => setState(() => _emoji = e)),
                ],
              ),
              const SizedBox(height: 16),
              Text('WHERE', style: ed.label),
              const SizedBox(height: 6),
              Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                DualAction(label: 'Use where I am now', onTap: _busy ? null : _here),
                if (_busy) ...[const SizedBox(width: 12), const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))],
              ]),
              const SizedBox(height: 8),
              TextField(
                controller: _query,
                style: ed.body,
                textInputAction: TextInputAction.search,
                onChanged: _onTyping,
                onSubmitted: (_) => _run(),
                decoration: InputDecoration(
                  hintText: 'Search a shop, gym, church or address, or paste a Google Maps link',
                  hintMaxLines: 2,
                  suffixIcon: IconButton(tooltip: 'Search', icon: const Icon(Icons.search), onPressed: () => _run()),
                ),
              ),
              const SizedBox(height: 10),
              Text('NEARBY', style: ed.label),
              const SizedBox(height: 6),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final c in PlaceSearch.categories)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text('${c.emoji} ${c.label}'),
                          selected: _category == c.label,
                          onSelected: _busy ? null : (_) => _nearby(c),
                        ),
                      ),
                  ],
                ),
              ),
              for (final h in _hits)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Text(_emojiFor(h.kind), style: const TextStyle(fontSize: 20)),
                  title: Text(h.name, style: ed.entry),
                  subtitle: Text([h.kind, h.distanceLabel, h.address].where((s) => s.isNotEmpty).join(' · '), style: ed.meta),
                  onTap: () => _choose(h),
                ),
              const SizedBox(height: 6),
              DualAction(label: 'Can’t find it? Look it up in Google Maps  →', muted: true, onTap: _openGoogleMaps),
              if (_note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_note!, style: ed.meta)),
              if (_lat != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('📍 ${_address.isEmpty ? '${_lat!.toStringAsFixed(5)}, ${_lng!.toStringAsFixed(5)}' : _address}', style: ed.meta),
                ),
              const SizedBox(height: 16),
              Text('HOW CLOSE · ${_radiusLabel(_radius).toUpperCase()}', style: ed.label),
              Slider(
                value: _radiusToSlider(_radius),
                onChanged: (v) => setState(() => _radius = _sliderToRadius(v)),
              ),
              Text('Small for a building (100–200 m), large for a whole town or market area (1–5 km).', style: ed.meta),
              const SizedBox(height: 6),
              Text('Search uses OpenStreetMap, which sees what you type and your rough area (about 1 km).', style: ed.meta.copyWith(fontSize: 11)),
              const SizedBox(height: 18),
              Row(
                children: [
                  DualAction(label: 'Cancel', muted: true, onTap: () => Navigator.pop(context)),
                  const Spacer(),
                  DualAction(
                    primary: true,
                    label: 'Save place',
                    onTap: !ready
                        ? null
                        : () => Navigator.pop(
                              context,
                              SavedPlace(
                                id: widget.editing?.id ?? newId(),
                                name: _name.text.trim(),
                                emoji: _emoji,
                                lat: _lat!,
                                lng: _lng!,
                                radius: _radius,
                                address: _address,
                              ),
                            ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The slider runs 80 m … 5 km on a curve, so small radii get fine control.
  static double _radiusToSlider(double r) => math.sqrt(((r - 80) / 4920).clamp(0.0, 1.0));
  static double _sliderToRadius(double v) {
    final r = 80 + 4920 * v * v;
    if (r < 1000) return (r / 10).round() * 10.0;
    return (r / 100).round() * 100.0;
  }
}

// --- One place: its rules -------------------------------------------------------

class PlaceDetailPage extends ConsumerWidget {
  final String placeId;
  const PlaceDetailPage({super.key, required this.placeId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ed = Dx.of(context);
    final place = ref.watch(savedPlacesProvider).where((p) => p.id == placeId).firstOrNull;
    if (place == null) return const _PlainScaffold(child: SizedBox.shrink());
    final rules = ref.watch(placeRulesProvider).where((r) => r.placeId == placeId).toList();
    final c = PlaceRuleCompiler(
      places: [place],
      tasks: ref.watch(tasksProvider),
      habits: ref.watch(habitsProvider),
      shopping: ref.watch(shoppingProvider),
      notes: ref.watch(notesProvider),
    );

    return DualPage(
      kicker: '${place.emoji} Place',
      title: place.name,
      standfirst: '${_radiusLabel(place.radius)}${place.address.isEmpty ? '' : ' · ${place.address}'}',
      actionLabel: 'Add a reminder',
      onAction: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaceRuleEditor(placeId: placeId))),
      children: [
            DualSection('What happens here', count: rules.length, children: [
            if (rules.isEmpty)
              DualEmpty(
                title: 'Nothing yet',
                message: 'Remind yourself of a task, tick off a habit like a workout or prayer, or read out your shopping list here.',
                actionLabel: 'Add a reminder',
                onAction: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaceRuleEditor(placeId: placeId))),
              ),
            for (final r in rules)
              DualEntry(
                id: 'rule-${r.id}',
                leading: r.autoComplete ? '✓' : (r.speak ? '🗣' : '🔔'),
                title: c.words(r)?.title ?? '${r.link.label} (nothing to remind about right now)',
                meta: '${r.trigger.label}${r.trigger == PlaceTrigger.stay ? ' (${r.dwellMinutes} min)' : ''} · '
                    '${r.autoComplete ? 'ticks it off' : 'reminds'}${r.enabled ? '' : ' · paused'}',
                done: !r.enabled,
                trailingWidget: Switch(
                  value: r.enabled,
                  onChanged: (v) => ref.read(placeRulesProvider.notifier).setEnabled(r.id, v),
                ),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaceRuleEditor(placeId: placeId, editing: r))),
              ),
            ]),
            DualSection('Place', children: [
            Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              DualAction(
                label: 'Edit place',
                onTap: () async {
                  final p = await showPlaceSheet(context, editing: place);
                  if (p != null) ref.read(savedPlacesProvider.notifier).update(p);
                },
              ),
              const SizedBox(width: 18),
              DualAction(
                label: 'Delete',
                muted: true,
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Delete ${place.name}?'),
                      content: Text('Its ${_count(rules.length, 'reminder')} will stop too.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
                        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                      ],
                    ),
                  );
                  if (ok == true && context.mounted) {
                    ref.read(placeRulesProvider.notifier).removeForPlace(place.id);
                    ref.read(savedPlacesProvider.notifier).remove(place.id);
                    Navigator.of(context).pop();
                  }
                },
              ),
            ]),
            const SizedBox(height: 8),
            Text('Tip: a rule pauses on its own once its task is done or its shopping list is empty.', style: ed.meta),
            ]),
      ],
    );
  }
}

// --- Rule editor ----------------------------------------------------------------

class PlaceRuleEditor extends ConsumerStatefulWidget {
  final String placeId;
  final PlaceRule? editing;
  const PlaceRuleEditor({super.key, required this.placeId, this.editing});

  @override
  ConsumerState<PlaceRuleEditor> createState() => _PlaceRuleEditorState();
}

class _PlaceRuleEditorState extends ConsumerState<PlaceRuleEditor> {
  late PlaceRule _r = widget.editing ?? PlaceRule(id: newId(), placeId: widget.placeId);
  late final _message = TextEditingController(text: _r.message);
  late final _speech = TextEditingController(text: _r.speech);
  late final _store = TextEditingController(text: _r.link == PlaceLink.shopping ? _r.linkId : '');

  @override
  void dispose() {
    _message.dispose();
    _speech.dispose();
    _store.dispose();
    super.dispose();
  }

  PlaceRule get _current => _r.copyWith(
        message: _message.text.trim(),
        speech: _speech.text.trim(),
        linkId: _r.link == PlaceLink.shopping ? _store.text.trim() : _r.linkId,
      );

  void _set(PlaceRule r) => setState(() => _r = r);

  bool get _valid => switch (_r.link) {
        PlaceLink.task || PlaceLink.habit || PlaceLink.note => _r.linkId.isNotEmpty,
        PlaceLink.custom => _message.text.trim().isNotEmpty,
        PlaceLink.shopping => true,
      };

  PlaceRuleCompiler _compiler() => PlaceRuleCompiler(
        places: ref.read(savedPlacesProvider),
        tasks: ref.read(tasksProvider),
        habits: ref.read(habitsProvider),
        shopping: ref.read(shoppingProvider),
        notes: ref.read(notesProvider),
      );

  String _linkName() {
    switch (_r.link) {
      case PlaceLink.task:
        return ref.read(tasksProvider).where((t) => t.id == _r.linkId).firstOrNull?.title ?? 'Choose a task';
      case PlaceLink.habit:
        return ref.read(habitsProvider).where((h) => h.id == _r.linkId).firstOrNull?.title ?? 'Choose a habit';
      case PlaceLink.note:
        return ref.read(notesProvider).where((n) => n.id == _r.linkId).firstOrNull?.title ?? 'Choose a note';
      default:
        return '';
    }
  }

  Future<void> _pickItem() async {
    final ed = Dx.of(context);
    final items = switch (_r.link) {
      PlaceLink.task => [for (final t in ref.read(tasksProvider)) if (!t.completed) (t.id, t.title)],
      PlaceLink.habit => [for (final h in ref.read(habitsProvider)) (h.id, h.title)],
      PlaceLink.note => [for (final n in ref.read(notesProvider)) (n.id, n.title.isEmpty ? 'Untitled note' : n.title)],
      _ => <(String, String)>[],
    };
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: ed.paper,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: items.isEmpty
              ? Padding(padding: const EdgeInsets.all(28), child: Text('Nothing to choose yet. Add one first.', style: ed.body))
              : ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  children: [for (final (id, title) in items) ListTile(title: Text(title, style: ed.entry), onTap: () => Navigator.pop(ctx, id))],
                ),
        ),
      ),
    );
    if (picked != null) _set(_r.copyWith(linkId: picked));
  }

  Future<void> _pickSound() async {
    final ed = Dx.of(context);
    final presets = [...AestheticAudioService.notificationPresets, ...AestheticAudioService.alarmPresets];
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: ed.paper,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              ListTile(title: Text('App notification sound', style: ed.entry), subtitle: Text('The one chosen in Settings · Sounds', style: ed.meta), onTap: () => Navigator.pop(ctx, '')),
              ListTile(title: Text('No sound', style: ed.entry), subtitle: Text('Vibrate and voice only', style: ed.meta), onTap: () => Navigator.pop(ctx, 'none')),
              for (final s in presets)
                ListTile(
                  leading: Icon(s.icon, color: s.accentColor),
                  title: Text(s.name, style: ed.entry),
                  subtitle: Text(s.subtitle, style: ed.meta),
                  trailing: IconButton(
                    tooltip: 'Play',
                    icon: const Icon(Icons.play_arrow),
                    onPressed: () => AestheticAudioService().previewSound(soundId: s.id, isAlarm: s.isAlarm),
                  ),
                  onTap: () => Navigator.pop(ctx, s.id),
                ),
              ListTile(
                leading: const Icon(Icons.library_music_outlined),
                title: Text('My own sound…', style: ed.entry),
                subtitle: Text('MP3, WAV, M4A, OGG from your phone', style: ed.meta),
                onTap: () => Navigator.pop(ctx, 'custom'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null) return;
    if (choice != 'custom') {
      _set(_r.copyWith(sound: choice, soundPath: '', soundName: ''));
      return;
    }
    try {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['mp3', 'wav', 'm4a', 'aac', 'ogg']);
      final f = files.isEmpty ? null : files.first;
      if (f?.path == null) return;
      final kept = await PlacesBridge.importSound(f!.path!);
      _set(_r.copyWith(sound: 'custom', soundPath: kept ?? f.path!, soundName: f.name));
    } catch (_) {
      AppToastEngine().notify(title: 'Could not use that file', message: 'Pick an audio file saved on the phone.', type: ToastType.alert);
    }
  }

  String _soundLabel() {
    if (_r.sound.isEmpty) return 'App notification sound';
    if (_r.sound == 'none') return 'No sound';
    if (_r.sound == 'custom') return _r.soundName.isEmpty ? 'My own sound' : _r.soundName;
    final all = [...AestheticAudioService.notificationPresets, ...AestheticAudioService.alarmPresets];
    return all.where((s) => s.id == _r.sound).firstOrNull?.name ?? _r.sound;
  }

  Map<String, dynamic>? _compiledForTest() {
    final c = _compiler();
    final r = _current.copyWith(enabled: true);
    return c.compile(r);
  }

  void _test() {
    final m = _compiledForTest();
    if (m == null) {
      AppToastEngine().notify(title: 'Nothing to remind about', message: 'The task is done, the list is empty, or nothing is chosen yet.', type: ToastType.info);
      return;
    }
    PlacesBridge.test(m);
  }

  void _save() {
    ref.read(placeRulesProvider.notifier).upsert(_current);
    Navigator.of(context).pop();
    AppToastEngine().notify(title: 'Reminder saved', message: 'It works in the background, even with the app closed.', type: ToastType.success);
  }

  @override
  Widget build(BuildContext context) {
    final ed = Dx.of(context);
    final place = ref.watch(savedPlacesProvider).where((p) => p.id == widget.placeId).firstOrNull;
    final r = _r;
    final allDay = r.startMinute < 0 || r.endMinute < 0;
    final preview = _compiledForTest();

    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 22, bottom: 6), child: Text(t.toUpperCase(), style: ed.label));
    Widget chips<T>(List<T> values, T selected, String Function(T) name, void Function(T) onPick) => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final v in values) ChoiceChip(label: Text(name(v)), selected: v == selected, onSelected: (_) => onPick(v))],
        );

    return _PlainScaffold(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 120),
        children: [
          Text(widget.editing == null ? 'New reminder' : 'Edit reminder', style: ed.title),
          Text('${place?.emoji ?? '📍'} ${place?.name ?? ''}', style: ed.meta),

          label('When'),
          chips(PlaceTrigger.values, r.trigger, (t) => t.label, (t) => _set(r.copyWith(trigger: t))),
          if (r.trigger == PlaceTrigger.stay) ...[
            const SizedBox(height: 8),
            Text('After ${r.dwellMinutes} minutes there', style: ed.meta),
            Slider(min: 1, max: 60, divisions: 59, value: r.dwellMinutes.toDouble().clamp(1, 60), onChanged: (v) => _set(r.copyWith(dwellMinutes: v.round()))),
            Text('“Stay” avoids ticking things off when you just drive past.', style: ed.meta),
          ],

          label('About'),
          chips(PlaceLink.values, r.link, (l) => l.label, (l) => _set(r.copyWith(link: l, linkId: '', autoComplete: false))),
          if (r.link == PlaceLink.task || r.link == PlaceLink.habit || r.link == PlaceLink.note)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_linkName(), style: ed.entry),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickItem,
            ),
          if (r.link == PlaceLink.shopping) ...[
            TextField(
              controller: _store,
              style: ed.body,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Only items for this store (optional)', hintText: 'Leave empty for the whole list'),
            ),
          ],
          if (r.link == PlaceLink.task || r.link == PlaceLink.habit)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(r.link == PlaceLink.task ? 'Mark the task done when this happens' : 'Tick the habit off for today', style: ed.entry),
              subtitle: Text('Great for gym, church or a class: being there counts. Otherwise the notification has a “Mark done” button.', style: ed.meta),
              value: r.autoComplete,
              onChanged: (v) => _set(r.copyWith(autoComplete: v, trigger: v && r.trigger == PlaceTrigger.arrive ? PlaceTrigger.stay : null)),
            ),

          label('Message'),
          TextField(
            controller: _message,
            style: ed.body,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(hintText: r.link == PlaceLink.custom ? 'What should I remind you?' : 'Optional: your own words instead'),
          ),

          label('Sound'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.music_note_outlined),
            title: Text(_soundLabel(), style: ed.entry),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickSound,
          ),

          label('Voice'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Say it out loud', style: ed.entry),
            subtitle: Text('Spoken by your phone, even with the app closed', style: ed.meta),
            value: r.speak,
            onChanged: (v) => _set(r.copyWith(speak: v)),
          ),
          if (r.speak) ...[
            TextField(
              controller: _speech,
              style: ed.body,
              maxLines: 2,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: preview == null ? 'What to say' : 'Default: “${preview['speech']}”',
                hintMaxLines: 3,
              ),
            ),
            Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              DualAction(
                label: 'Hear it',
                onTap: () {
                  final text = _speech.text.trim().isNotEmpty ? _speech.text.trim() : (preview?['speech'] as String? ?? 'This is how your reminder sounds.');
                  PlacesBridge.speak(text, ref.read(placeVoiceProvider));
                },
              ),
              const SizedBox(width: 18),
              DualAction(label: 'Change voice', muted: true, onTap: () => showVoiceSheet(context)),
            ]),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Play even on silent', style: ed.entry),
            subtitle: Text('Off keeps a silent phone quiet, e.g. in church or a meeting', style: ed.meta),
            value: r.ignoreSilent,
            onChanged: (v) => _set(r.copyWith(ignoreSilent: v)),
          ),

          label('Days'),
          Wrap(spacing: 6, children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(
                label: Text(const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][d - 1]),
                selected: r.days.isEmpty || r.days.contains(d),
                onSelected: (on) {
                  final set = r.days.isEmpty ? {1, 2, 3, 4, 5, 6, 7} : r.days.toSet();
                  on ? set.add(d) : set.remove(d);
                  _set(r.copyWith(days: set.length == 7 ? const [] : (set.toList()..sort())));
                },
              ),
          ]),

          label('Hours'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Any time of day', style: ed.entry),
            value: allDay,
            onChanged: (v) => _set(v ? r.copyWith(startMinute: -1, endMinute: -1) : r.copyWith(startMinute: 6 * 60, endMinute: 22 * 60)),
          ),
          if (!allDay)
            Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              DualAction(label: 'From ${_hm(r.startMinute)}', onTap: () => _pickTime(true)),
              const SizedBox(width: 18),
              DualAction(label: 'Until ${_hm(r.endMinute)}', onTap: () => _pickTime(false)),
            ]),

          label('Not more often than'),
          chips(const [30, 60, 120, 360, 720, 1440], r.cooldownMinutes, (m) => m < 60 ? '$m min' : (m == 1440 ? 'once a day' : '${m ~/ 60} h'),
              (m) => _set(r.copyWith(cooldownMinutes: m))),

          const SizedBox(height: 28),
          Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            DualAction(label: 'Test now', muted: true, onTap: _test),
            if (widget.editing != null) ...[
              const SizedBox(width: 18),
              DualAction(
                label: 'Delete',
                muted: true,
                onTap: () {
                  ref.read(placeRulesProvider.notifier).remove(r.id);
                  Navigator.of(context).pop();
                },
              ),
            ],
          ]),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerRight, child: DualAction(label: 'Save', primary: true, onTap: _valid ? _save : null)),
        ],
      ),
    );
  }

  static String _hm(int minutes) => '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Future<void> _pickTime(bool start) async {
    final m = start ? _r.startMinute : _r.endMinute;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
    if (t == null) return;
    final v = t.hour * 60 + t.minute;
    _set(start ? _r.copyWith(startMinute: v) : _r.copyWith(endMinute: v));
  }
}

// --- Voice settings ---------------------------------------------------------------

Future<void> showVoiceSheet(BuildContext context) {
  final ed = Dx.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: ed.paper,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => const _VoiceSheet(),
  );
}

class _VoiceSheet extends ConsumerStatefulWidget {
  const _VoiceSheet();

  @override
  ConsumerState<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends ConsumerState<_VoiceSheet> {
  List<PhoneVoice>? _voices;
  bool _allLanguages = false;

  @override
  void initState() {
    super.initState();
    PlacesBridge.voices().then((v) {
      if (mounted) setState(() => _voices = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ed = Dx.of(context);
    final v = ref.watch(placeVoiceProvider);
    final n = ref.read(placeVoiceProvider.notifier);
    final lang = Localizations.localeOf(context).languageCode;
    final shown = (_voices ?? const <PhoneVoice>[]).where((x) => _allLanguages || x.locale.startsWith(lang)).toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          children: [
            Text('Reminder voice', style: ed.title),
            const SizedBox(height: 4),
            Text('Uses your phone’s own voices, so it works offline and with the app closed. Natural-sounding voices are marked ★.', style: ed.meta),
            const SizedBox(height: 12),
            Text('SPEED · ${v.rate.toStringAsFixed(1)}', style: ed.label),
            Slider(min: 0.5, max: 1.8, divisions: 13, value: v.rate.clamp(0.5, 1.8), onChanged: (x) => n.set(PlaceVoice(name: v.name, rate: x, pitch: v.pitch))),
            Text('PITCH · ${v.pitch.toStringAsFixed(1)}', style: ed.label),
            Slider(min: 0.5, max: 1.8, divisions: 13, value: v.pitch.clamp(0.5, 1.8), onChanged: (x) => n.set(PlaceVoice(name: v.name, rate: v.rate, pitch: x))),
            Wrap(spacing: 0, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              DualAction(label: 'Hear it', onTap: () => PlacesBridge.speak('You’re at the gym. Your workout is ticked off for today. Nice work!', v)),
              const SizedBox(width: 18),
              const DualAction(label: 'Get more voices', muted: true, onTap: PlacesBridge.installVoices),
            ]),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Show every language', style: ed.entry),
              value: _allLanguages,
              onChanged: (x) => setState(() => _allLanguages = x),
            ),
            RadioListTile<String>(
              contentPadding: EdgeInsets.zero,
              value: '',
              groupValue: v.name,
              title: Text('Phone’s default voice', style: ed.entry),
              onChanged: (_) => n.set(PlaceVoice(rate: v.rate, pitch: v.pitch)),
            ),
            if (_voices == null) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
            for (final x in shown)
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: x.name,
                groupValue: v.name,
                title: Text('${x.quality >= 400 ? '★ ' : ''}${x.language}', style: ed.entry),
                subtitle: Text('${x.name}${x.network ? ' · needs internet' : ''}', style: ed.meta),
                secondary: IconButton(
                  tooltip: 'Hear it',
                  icon: const Icon(Icons.play_arrow),
                  onPressed: () => PlacesBridge.speak('Hi, I will remind you when you get there.', PlaceVoice(name: x.name, rate: v.rate, pitch: v.pitch)),
                ),
                onChanged: (_) => n.set(PlaceVoice(name: x.name, rate: v.rate, pitch: v.pitch)),
              ),
          ],
        ),
      ),
    );
  }
}
