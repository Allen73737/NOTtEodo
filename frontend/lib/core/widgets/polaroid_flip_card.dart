import '../services/cloudinary_media_service.dart';
import 'skeleton_loader.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../app/theme/app_colors.dart';
import 'package:notteodo/core/editorial/editorial_mode.dart';

class PolaroidFlipCard extends StatefulWidget {
  final String title;
  final String date;
  final String imageUrl;
  final String handwrittenNote;
  final Widget? frontChild;
  final VoidCallback? onDoubleTap;

  const PolaroidFlipCard({
    super.key,
    required this.title,
    required this.date,
    required this.imageUrl,
    required this.handwrittenNote,
    this.frontChild,
    this.onDoubleTap,
  });

  @override
  State<PolaroidFlipCard> createState() => _PolaroidFlipCardState();
}

class _PolaroidFlipCardState extends State<PolaroidFlipCard> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  bool _showFront = true;
  bool _didHaptic = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));
    _animation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _controller.addListener(() {
      final v = _controller.value;
      if (!_didHaptic && ((_showFront && v >= 0.5) || (!_showFront && v <= 0.5))) {
        _didHaptic = true;
        HapticFeedback.selectionClick();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _flipCard() {
    _didHaptic = false;
    HapticFeedback.mediumImpact();
    if (_showFront) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
    setState(() {
      _showFront = !_showFront;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryTextColor = isDark ? const Color(0xFFF4F1EA) : AppColors.primary;
    final subtextColor = isDark ? AppColors.darkTextSecondary : AppColors.onSurfaceVariant;

    return GestureDetector(
      onTap: _flipCard,
      onDoubleTap: widget.onDoubleTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              widget.onDoubleTap!();
            },
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, child) {
          final angle = _animation.value * pi;
          final isUnder = angle > pi / 2;

          return Transform(
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateY(angle),
            alignment: Alignment.center,
            child: isUnder
                ? Transform(
                    transform: Matrix4.identity()..rotateY(pi),
                    alignment: Alignment.center,
                    child: _buildBackCard(isDark, primaryTextColor, subtextColor),
                  )
                : _buildFrontCard(isDark, primaryTextColor, subtextColor),
          );
        },
      ),
    );
  }

  Widget _buildUniversalImage(String url, bool isDark) {
    final bgColor = isDark ? const Color(0xFF0D0C0B) : const Color(0xFFF6F3EB);
    final accentColor = isDark ? AppColors.goldLight : AppColors.secondary;
    final placeholder = Container(
      height: 136,
      width: double.infinity,
      color: accentColor.withValues(alpha: 0.10),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.photo_library_outlined, color: accentColor, size: 28),
            const SizedBox(height: 6),
            Text(
              'Aesthetic Inspiration',
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: accentColor,
              ),
            ),
          ],
        ),
      ),
    );

    if (url.trim().isEmpty) return placeholder;

    final optimizedUrl = CloudinaryMediaService.getTransformedUrl(url, 'f_auto,q_auto,w_1080');

    Widget wrapCardImage(Widget img) {
      return Container(
        height: 136,
        width: double.infinity,
        color: bgColor,
        alignment: Alignment.center,
        child: img,
      );
    }

    Widget buildNetworkImg(String u) {
      return wrapCardImage(
        Image.network(
          u,
          fit: BoxFit.contain,
          cacheWidth: 1080,
          filterQuality: FilterQuality.medium,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return Container(
              height: 136,
              width: double.infinity,
              color: bgColor,
              child: const SkeletonShimmer(
                child: SkeletonBox(
                  height: 136,
                  width: double.infinity,
                  borderRadius: 8,
                ),
              ),
            );
          },
          errorBuilder: (_, __, ___) => placeholder,
        ),
      );
    }

    if (url.startsWith('http://') || url.startsWith('https://') || kIsWeb) {
      return buildNetworkImg(optimizedUrl);
    } else {
      try {
        final f = File(url);
        if (f.existsSync()) {
          return wrapCardImage(
            Image.file(
              f,
              fit: BoxFit.contain,
              cacheWidth: 1080,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => placeholder,
            ),
          );
        }
      } catch (_) {}
      return placeholder;
    }
  }

  Widget _buildFrontCard(bool isDark, Color primaryTextColor, Color subtextColor) {
    return Container(
      height: 220,
      padding: const EdgeInsets.all(12),
      decoration: edBox(
        color: isDark ? const Color(0xFF000000) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? AppColors.goldBorderDark : AppColors.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : AppColors.primary).withValues(alpha: isDark ? 0.35 : 0.08),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _buildUniversalImage(widget.imageUrl, isDark),
          ),
          const SizedBox(height: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: GoogleFonts.bodoniModa(fontSize: 14, fontWeight: FontWeight.bold, color: primaryTextColor),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Tap to flip 🔄',
                    style: GoogleFonts.dmSans(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isDark ? AppColors.goldLight : AppColors.secondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(widget.date, style: GoogleFonts.dmSans(fontSize: 11, color: subtextColor)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBackCard(bool isDark, Color primaryTextColor, Color subtextColor) {
    final noteAccent = isDark ? AppColors.goldLight : AppColors.secondary;
    return Container(
      height: 220,
      padding: const EdgeInsets.all(16),
      decoration: edBox(
        color: isDark ? const Color(0xFF000000) : const Color(0xFFFAF7F0),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isDark ? AppColors.goldBorderDark : noteAccent.withValues(alpha: 0.4), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : noteAccent).withValues(alpha: isDark ? 0.35 : 0.12),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Backstage notes', style: GoogleFonts.dmSans(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.1, color: noteAccent)),
                  Icon(Icons.flip, size: 14, color: noteAccent),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '"${widget.handwrittenNote}"',
                style: GoogleFonts.dmSans(fontSize: 13, fontStyle: FontStyle.italic, color: primaryTextColor, height: 1.5),
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
          Text('Archived Memoir · Tap to flip front', style: GoogleFonts.dmSans(fontSize: 11, color: subtextColor)),
        ],
      ),
    );
  }
}
