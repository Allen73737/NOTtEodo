import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../editorial/editorial_kit.dart';
import 'card_kit.dart';

/// What someone picked in [showGroupChooser].
sealed class GroupChoice {
  const GroupChoice();
}

/// Put the items in this group (new or existing).
class JoinGroup extends GroupChoice {
  final String name;
  const JoinGroup(this.name);
}

/// Take the items out of their group.
class LeaveGroup extends GroupChoice {
  const LeaveGroup();
}

/// A sheet for grouping without dragging: start a new group, add to one that exists,
/// or take the items out of theirs. [noun] names the kind of group ('group', 'board').
/// Returns null when dismissed.
Future<GroupChoice?> showGroupChooser(
  BuildContext context, {
  required String title,
  required List<String> groups,
  String? current,
  String noun = 'group',
  String? suggestion,
}) async {
  final c = CardInk.of(context);
  final others = groups.where((g) => g != current).toList();
  final picked = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.dark ? const Color(0xFF0E0C0C) : const Color(0xFFFFFDF8),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) {
      Widget row(IconData icon, String label, Object result, {String? note, bool strong = false}) => ListTile(
            leading: Icon(icon, size: 19, color: strong ? c.mark : c.muted),
            title: Text(label, style: c.body.copyWith(fontWeight: strong ? FontWeight.w700 : FontWeight.w500, color: strong ? c.mark : c.ink)),
            subtitle: note == null ? null : Text(note, style: c.meta),
            onTap: () => Navigator.pop(ctx, result),
          );
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(title, style: c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                row(LucideIcons.folderPlus, 'New $noun…', 'new', strong: true),
                if (others.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text('Add to an existing $noun', style: c.label),
                  ),
                  for (final g in others) row(LucideIcons.folder, g, JoinGroup(g)),
                ],
                if (current != null) ...[
                  const Divider(height: 20),
                  row(LucideIcons.folderMinus, 'Remove from "$current"', const LeaveGroup()),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
  if (picked == 'new') {
    if (!context.mounted) return null;
    final name = await showEditorialPrompt(
      context,
      title: 'New $noun',
      hint: '${noun[0].toUpperCase()}${noun.substring(1)} name',
      initial: suggestion ?? '',
      confirmLabel: 'Create',
    );
    final trimmed = name?.trim();
    return trimmed == null || trimmed.isEmpty ? null : JoinGroup(trimmed);
  }
  return picked is GroupChoice ? picked : null;
}
