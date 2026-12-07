import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/theme/app_colors.dart';
import '../services/device_media_service.dart';

/// Prompts the user to either take a fresh picture using the camera right now
/// or pick an existing photo from device storage, then returns the selected image.
Future<DeviceMediaResult?> pickImageWithSourceChoice(
  BuildContext context, {
  String title = 'Add Photo',
  String subtitle = 'Capture right now with your camera or upload from device.',
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final bg = isDark ? const Color(0xFF12100E) : const Color(0xFFFAF7F0);
  final cardBg = isDark ? const Color(0xFF1A1715) : Colors.white;
  final border = isDark ? const Color(0xFF282320) : const Color(0xFFE8E2D7);
  final ink = isDark ? const Color(0xFFF6F2EA) : const Color(0xFF1A1816);
  final muted = isDark ? const Color(0xFF9F968E) : const Color(0xFF6B635B);
  final accent = isDark ? const Color(0xFFD0485A) : AppColors.secondary;

  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: border),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: GoogleFonts.bodoniModa(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: GoogleFonts.dmSans(fontSize: 12.5, color: muted),
            ),
            const SizedBox(height: 16),
            _SourceOptionTile(
              icon: LucideIcons.camera,
              title: 'Take Photo with Camera',
              subtitle: 'Capture a picture directly right now',
              accent: accent,
              cardBg: cardBg,
              border: border,
              ink: ink,
              muted: muted,
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.pop(ctx, ImageSource.camera);
              },
            ),
            const SizedBox(height: 10),
            _SourceOptionTile(
              icon: LucideIcons.uploadCloud,
              title: 'Upload Photo from Device',
              subtitle: 'Choose an existing image from gallery or files',
              accent: accent,
              cardBg: cardBg,
              border: border,
              ink: ink,
              muted: muted,
              onTap: () {
                HapticFeedback.selectionClick();
                Navigator.pop(ctx, ImageSource.gallery);
              },
            ),
          ],
        )),
      ),
    ),
  );

  if (source == null) return null;
  return DeviceMediaService().pickImage(source: source);
}

class _SourceOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final Color cardBg;
  final Color border;
  final Color ink;
  final Color muted;
  final VoidCallback onTap;

  const _SourceOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.cardBg,
    required this.border,
    required this.ink,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.dmSans(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 16, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
