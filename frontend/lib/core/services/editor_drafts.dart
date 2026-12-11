import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Unsaved editor text kept on the device, so closing an editor by mistake,
/// the app being killed, or the phone restarting never loses what was typed.
///
/// One draft per item being edited (or one per kind for a new item). A draft is
/// removed when the item is saved, deleted, or the user chooses Discard.
class EditorDrafts {
  EditorDrafts._();

  static const _prefix = 'editor_draft:';

  /// Drafts older than this are dropped rather than restored.
  static const maxAge = Duration(days: 30);

  static String key(String kind, String? itemId) => '$_prefix$kind:${itemId ?? 'new'}';

  static Future<Map<String, Object?>?> load(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final map = (jsonDecode(raw) as Map).cast<String, Object?>();
      final at = DateTime.tryParse(map['savedAt'] as String? ?? '');
      if (at == null || DateTime.now().difference(at) > maxAge) {
        await prefs.remove(key);
        return null;
      }
      return map;
    } catch (_) {
      await prefs.remove(key);
      return null;
    }
  }

  static Future<void> save(String key, Map<String, Object?> fields) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode({...fields, 'savedAt': DateTime.now().toIso8601String()}));
  }

  static Future<void> clear(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
