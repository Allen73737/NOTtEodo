import 'dart:async';
import '../../../core/services/cloudinary_media_service.dart';
import '../../../core/services/sanctuary_supabase_service.dart';
import '../../../core/widgets/app_toast_engine.dart';
import '../../../core/widgets/media_source_sheet.dart';
import 'package:flutter/material.dart';
import 'package:notteodo/core/widgets/card_kit.dart' show CardTabs, cardDockClearance;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/widgets/bento_pod.dart';
import '../../../core/widgets/polaroid_flip_card.dart';
import '../../../core/widgets/ribbon_bookmark.dart';
import '../../../core/widgets/rubber_sticker_stamp.dart';
import '../../../core/widgets/fluid_ui_effects.dart';
import '../../../core/motion/motion.dart';
import '../../../core/state/sanctuary_state.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/entry_editor.dart';
import '../../../core/widgets/group_chooser_sheet.dart';

class MoodboardScreen extends ConsumerStatefulWidget {
  const MoodboardScreen({super.key});

  @override
  ConsumerState<MoodboardScreen> createState() => _MoodboardScreenState();
}

class _MoodboardScreenState extends ConsumerState<MoodboardScreen> {
  /// The board being shown: 'All', a board's name, or 'Unsorted'.
  String _board = 'All';

  /// Puts [pin] on a new board, an existing one, or takes it off its board.
  Future<void> _chooseBoard(MoodboardPin pin, List<String> boards) async {
    final current = pin.board.trim().isEmpty ? null : pin.board.trim();
    final choice = await showGroupChooser(
      context,
      title: 'Board for "${pin.title}"',
      groups: boards,
      current: current,
      noun: 'board',
    );
    if (!mounted || choice == null) return;
    final pins = ref.read(moodboardProvider.notifier);
    switch (choice) {
      case JoinGroup(:final name):
        pins.moveToBoard(pin.id, name);
        AppToastEngine().notify(title: 'Added to "$name"', message: '"${pin.title}" is on the $name board.');
      case LeaveGroup():
        pins.moveToBoard(pin.id, '');
        AppToastEngine().notify(title: 'Removed from "$current"', message: '"${pin.title}" is now unsorted.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryTextColor = isDark ? AppColors.darkTextPrimary : AppColors.primary;

    final allPins = ref.watch(moodboardProvider);
    final boards = {for (final p in allPins) if (p.board.trim().isNotEmpty) p.board.trim()}.toList()..sort();
    final tabs = ['All', ...boards, if (boards.isNotEmpty && allPins.any((p) => p.board.trim().isEmpty)) 'Unsorted'];
    final board = tabs.contains(_board) ? _board : 'All';
    final pins = switch (board) {
      'All' => allPins,
      'Unsorted' => allPins.where((p) => p.board.trim().isEmpty).toList(),
      _ => allPins.where((p) => p.board.trim() == board).toList(),
    };

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 16, 24, cardDockClearance(context) + 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(builder: (context, constraints) {
            final actions = Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
              Pressable(
                pressedScale: 0.95,
                hoverLift: 0,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primaryTextColor,
                    side: BorderSide(color: isDark ? const Color(0xFF1E1E1E) : const Color(0xFFE8E3D8)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onPressed: () async {
                    final media = await pickImageWithSourceChoice(
                      context,
                      title: 'Add Inspiration Photo',
                    );
                    if (media != null && context.mounted) {
                      final nameCtrl = TextEditingController();
                      final noteCtrl = TextEditingController();
                      final isDark = Theme.of(context).brightness == Brightness.dark;

                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
        scrollable: true,
                          backgroundColor: isDark ? const Color(0xFF141210) : const Color(0xFFFAF7F0),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          title: Text('Name Your Inspiration Pin', style: GoogleFonts.bodoniModa(fontSize: 18, fontWeight: FontWeight.bold)),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextField(
                                controller: nameCtrl,
                                autofocus: true,
                                decoration: const InputDecoration(
                                  labelText: 'Pin Name / Title',
                                  hintText: 'e.g. Minimal Studio, Autumn Colours',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: noteCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Handwritten Note (optional)',
                                  hintText: 'e.g. Colors for the studio renovation',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.secondary, foregroundColor: Colors.white),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Save Pin'),
                            ),
                          ],
                        ),
                      );

                      if (saved == true && context.mounted) {
                        final chosenTitle = nameCtrl.text.trim().isEmpty ? 'Inspiration Pin' : nameCtrl.text.trim();
                        final chosenNote = noteCtrl.text.trim().isEmpty ? 'Added from photos' : noteCtrl.text.trim();
                        final pin = ref.read(moodboardProvider.notifier).addPin(
                          title: chosenTitle,
                          imageUrl: media.path,
                          note: chosenNote,
                        );
                        AppToastEngine().notifyAnimated(
                          title: 'Photo Pinned',
                          message: '"$chosenTitle" added to Moodboard.',
                          type: ToastType.success,
                        );

                        if (media.bytes != null && SanctuarySupabaseService().isConnectedToCloud) {
                          unawaited(() async {
                            try {
                              final cloudRes = await CloudinaryMediaService().uploadBytes(
                                bytes: media.bytes!,
                                filename: media.name.isNotEmpty ? media.name : 'pin_${pin.id}.jpg',
                                category: 'moodboard',
                              );
                              if (cloudRes != null && cloudRes.secureUrl.isNotEmpty) {
                                ref.read(moodboardProvider.notifier).updatePin(
                                  pin.id,
                                  title: chosenTitle,
                                  imageUrl: cloudRes.secureUrl,
                                  note: chosenNote,
                                );
                              }
                            } catch (e) {
                              debugPrint('[Moodboard] Cloudinary background sync deferred: $e');
                            }
                          }());
                        }
                      }
                    }
                  },
                  icon: const Icon(LucideIcons.uploadCloud, size: 14),
                  label: const Text('Upload Photo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ),
              Pressable(
                pressedScale: 0.95,
                hoverLift: 0,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => openEntryEditor(context, EntryKind.pin),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add Pin', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              ],
            );
            final narrow = constraints.maxWidth < 520;
            final header = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Lifestyle', style: AppTypography.labelSm),
                    const SizedBox(height: 4),
                    Text(
                      'Moodboard',
                      style: GoogleFonts.bodoniModa(fontSize: 28, fontWeight: FontWeight.bold, color: primaryTextColor),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (!narrow) actions,
              const SizedBox(width: 8),
              const RibbonBookmark(color: AppColors.secondary, height: 48),
            ],
          );
            return narrow
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [header, const SizedBox(height: 12), actions])
                : header;
          }),
          const SizedBox(height: 24),

          // Rubber Stamp Header Card
          BentoPod(
            style: PodTextureStyle.glass,
            showWashiTape: true,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Inspiration board',
                        style: GoogleFonts.dmSans(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.1,
                          color: isDark ? AppColors.goldLight : AppColors.secondary,
                        ),
                      ),
                      Text(
                        'Visual Cards & Ideas',
                        style: GoogleFonts.bodoniModa(fontSize: 18, fontWeight: FontWeight.bold, color: primaryTextColor),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const RubberStickerStamp(style: RubberStampStyle.curated),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Boards: tap one to see only its pins. Use a pin's folder button to file it.
          if (boards.isNotEmpty) ...[
            CardTabs(options: tabs, selected: board, onSelected: (b) => setState(() => _board = b)),
            const SizedBox(height: 16),
          ],

          if (pins.isEmpty)
            EmptyState(
              icon: LucideIcons.image,
              title: 'Your board is empty',
              message: 'Pin an image link with a note to collect ideas and inspiration.',
              action: TextButton(onPressed: () => openEntryEditor(context, EntryKind.pin), child: const Text('Add a pin')),
            )
          else
          // 3D Polaroid Flip Cards List with Staggered Ripple
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: pins.length,
            itemBuilder: (context, idx) {
              final pin = pins[idx];
              return Reveal(style: RevealStyle.slideIn, distance: 18, child: Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: StaggeredEntrance(
                  index: idx,
                  stepDelayMs: 60,
                  child: Stack(
                    children: [
                      PolaroidFlipCard(
                        title: pin.title,
                        date: pin.date,
                        imageUrl: pin.imageUrl,
                        handwrittenNote: pin.note,
                        onDoubleTap: () => openEntryEditor(context, EntryKind.pin, editing: pin, startEditing: true),
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Row(
                          children: [
                            Material(
                              color: Colors.black.withValues(alpha: 0.45),
                              shape: const CircleBorder(),
                              child: IconButton(
                                tooltip: 'Board',
                                icon: const Icon(LucideIcons.folderPlus, size: 15, color: Colors.white),
                                onPressed: () => _chooseBoard(pin, boards),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Material(
                              color: Colors.black.withValues(alpha: 0.45),
                              shape: const CircleBorder(),
                              child: IconButton(
                                tooltip: 'Edit pin',
                                icon: const Icon(LucideIcons.pencil, size: 15, color: Colors.white),
                                onPressed: () => openEntryEditor(context, EntryKind.pin, editing: pin, startEditing: true),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (pin.board.trim().isNotEmpty && board == 'All')
                        Positioned(
                          top: 14,
                          left: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              pin.board.trim(),
                              style: GoogleFonts.dmSans(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ));
            },
          ),
        ].revealed(),
      ),
    );
  }
}
