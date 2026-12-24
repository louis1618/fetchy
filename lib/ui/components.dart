import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class MediaCover extends StatelessWidget {
  const MediaCover({
    super.key,
    this.source,
    this.height,
    this.icon = Icons.video_library_outlined,
    this.onImageReady,
  });
  final String? source;
  final double? height;
  final IconData icon;
  final VoidCallback? onImageReady;
  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Center(
        child: Icon(
          icon,
          size: 34,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .35),
        ),
      ),
    );
    Widget child = fallback;
    if (source != null && source!.isNotEmpty) {
      child = source!.startsWith('/')
          ? Image.file(
              File(source!),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            )
          : Image.network(
              source!,
              fit: BoxFit.cover,
              frameBuilder: (_, child, frame, _) {
                if (frame != null && onImageReady != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => onImageReady?.call(),
                  );
                }
                return child;
              },
              errorBuilder: (_, _, _) => fallback,
            );
    }
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: child),
    );
  }
}

class PlatformMark extends StatelessWidget {
  const PlatformMark(this.platform, {super.key, this.size = 24});

  final String platform;
  final double size;

  @override
  Widget build(BuildContext context) {
    final key = platformName(platform).toLowerCase();
    final scheme = Theme.of(context).colorScheme;
    final color = switch (key) {
      'youtube' => const Color(0xffff0033),
      'instagram' => const Color(0xffe03e87),
      'pinterest' => const Color(0xffe60023),
      'reddit' => const Color(0xffff4500),
      'facebook' => const Color(0xff1877f2),
      'x' || 'tiktok' => scheme.onSurface,
      _ => null,
    };
    if (color == null) return Icon(Icons.language_rounded, size: size);
    return Image.asset(
      'assets/platform/$key.png',
      width: size,
      height: size,
      color: color,
      excludeFromSemantics: true,
    );
  }
}

class FetchyLogo extends StatelessWidget {
  const FetchyLogo({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 220,
    height: 250,
    child: CustomPaint(painter: _LogoPainter()),
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();
  @override
  void paint(Canvas canvas, Size size) {
    void oval(Offset center, double rotation, List<Color> colors) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(rotation);
      final rect = Rect.fromCenter(center: Offset.zero, width: 90, height: 190);
      final paint = Paint()
        ..shader = LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(rect);
      canvas.drawOval(rect, paint);
      canvas.drawOval(
        rect.deflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(alpha: .35),
      );
      canvas.restore();
    }

    oval(const Offset(99, 98), math.pi * .2, [
      const Color(0xffb8ebff),
      const Color(0xff1680ff),
      const Color(0xff155be8),
    ]);
    oval(const Offset(126, 157), math.pi * .24, [
      const Color(0xff83d8ff),
      const Color(0xff8676f5),
      const Color(0xfff88dce),
    ]);
  }

  @override
  bool shouldRepaint(_LogoPainter old) => false;
}

String durationLabel(dynamic value) {
  final seconds = value is num ? value.toInt() : 0;
  if (seconds <= 0) return '';
  final m = seconds ~/ 60;
  return '${m ~/ 60 > 0 ? '${m ~/ 60}:' : ''}${m ~/ 60 > 0 ? (m % 60).toString().padLeft(2, '0') : m}:${(seconds % 60).toString().padLeft(2, '0')}';
}

String platformName(dynamic value) => switch ('$value'.toLowerCase()) {
  'youtube' => 'YouTube',
  'instagram' => 'Instagram',
  'tiktok' => 'TikTok',
  'x' || 'twitter' || 'x (twitter)' => 'X',
  'reddit' => 'Reddit',
  'pinterest' => 'Pinterest',
  'facebook' => 'Facebook',
  'other' => 'Other',
  'null' => '',
  _ => '$value',
};
