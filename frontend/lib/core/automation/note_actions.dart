import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/nlp_date_parser.dart';
import '../state/sanctuary_state.dart';
import 'automations.dart';

/// Actions Ask AI can take on the notes in front of it, done on the phone.
class NoteActions {
  NoteActions._();

  static final _askForTasks = RegExp(r'\b(make|create|add|turn|extract|pull)\b.*\b(tasks?|to-?dos?|action items?)\b', caseSensitive: false);

  static bool wantsTasks(String query) => _askForTasks.hasMatch(query);

  static final _actionWords = RegExp(
    r'\b(need to|have to|must|should|remember to|follow up|todo|to do|call|email|send|buy|book|pay|submit|renew|schedule|finish|prepare|review|fix|reply|order|pick up)\b',
    caseSensitive: false,
  );

  /// Checklist lines first; otherwise sentences that read like something to do.
  static List<String> actionItems(List<NoteItem> notes, {int max = 12}) {
    final out = <String>[];
    final seen = <String>{};
    void add(String s) {
      var t = s.trim().replaceAll(RegExp(r'^[-*•\d.)\s]+'), '');
      if (t.length < 3) return;
      if (t.length > 120) t = '${t.substring(0, 117)}…';
      final key = AutomationLogic.norm(t);
      if (key.isEmpty || !seen.add(key)) return;
      out.add(t[0].toUpperCase() + t.substring(1));
    }

    for (final n in notes) {
      AutomationLogic.todoLines(n.body).forEach(add);
    }
    if (out.isEmpty) {
      for (final n in notes) {
        for (final sentence in n.body.split(RegExp(r'(?<=[.!?])\s+|\n'))) {
          if (_actionWords.hasMatch(sentence)) add(sentence.replaceAll(RegExp(r'[.!?]+$'), ''));
        }
      }
    }
    return out.take(max).toList();
  }

  /// Adds the items as tasks, skipping ones already open. Returns what was added.
  static List<String> makeTasks(WidgetRef ref, List<NoteItem> notes) {
    final open = {for (final t in ref.read(tasksProvider)) if (!t.completed) AutomationLogic.norm(t.title)};
    final items = actionItems(notes).where((i) => !open.contains(AutomationLogic.norm(i))).toList();
    final n = ref.read(tasksProvider.notifier);
    final from = notes.length == 1 ? 'From the note “${notes.first.title}”' : 'From your notes';
    for (final i in items) {
      n.addTask(title: i, dueAt: NlpDateParser.tryParse(i), notes: from);
    }
    return items;
  }

  /// Saves an answer as a new note next to the ones it came from.
  static NoteItem saveAsNote(WidgetRef ref, {required String title, required String text, List<NoteItem> sources = const []}) {
    final space = sources.isNotEmpty ? sources.first.space : 'General Space';
    final from = sources.isEmpty ? '' : '\n\n— Based on: ${sources.map((n) => n.title).join(', ')}';
    return ref.read(notesProvider.notifier).addNote(
          title: title,
          space: space,
          tag: 'summary',
          excerpt: text.length > 140 ? '${text.substring(0, 140)}…' : text,
          content: '$text$from',
        );
  }
}
