import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Gradient;

import 'package:flutter/material.dart' hide Gradient;

import 'services.dart';
import 'theme.dart';

export 'services.dart';

/// What a drop says besides "here is the state".
enum Glyph { none, ok, no }

bool calm(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// The water drop that tells how a link or a login is doing.
class Drop extends StatelessWidget {
  const Drop({
    super.key,
    this.glyph = Glyph.none,
    this.width = 24,
    this.hollow = false,
    this.color,
  });

  final Glyph glyph;
  final double width;
  final bool hollow;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return CustomPaint(
      size: Size(width, width * 1.4),
      painter: _DropPainter(
        color ?? (glyph == Glyph.no ? tone.bad : tone.blue),
        tone.ground,
        glyph,
        hollow,
      ),
    );
  }
}

Path dropPath() => Path()
  ..moveTo(30, 4)
  ..relativeCubicTo(17, 21, 27, 34, 27, 49)
  ..arcToPoint(const Offset(3, 53), radius: const Radius.circular(27))
  ..cubicTo(3, 38, 13, 25, 30, 4)
  ..close();

class _DropPainter extends CustomPainter {
  const _DropPainter(this.body, this.mark, this.glyph, this.hollow);

  final Color body;
  final Color mark;
  final Glyph glyph;
  final bool hollow;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 60, size.height / 84);
    if (hollow) {
      canvas.drawPath(
        dropPath(),
        Paint()
          ..color = body
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      return;
    }
    canvas.drawPath(dropPath(), Paint()..color = body);
    final ink = Paint()
      ..color = mark
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (glyph) {
      case Glyph.none:
        break;
      case Glyph.ok:
        canvas.drawPath(
          Path()
            ..moveTo(19, 53)
            ..lineTo(27, 61)
            ..lineTo(42, 45),
          ink,
        );
      case Glyph.no:
        canvas.drawLine(const Offset(30, 38), const Offset(30, 54), ink);
        canvas.drawLine(const Offset(30, 65), const Offset(30, 65.1), ink);
    }
  }

  @override
  bool shouldRepaint(_DropPainter old) =>
      old.body != body ||
      old.mark != mark ||
      old.glyph != glyph ||
      old.hollow != hollow;
}

/// An outlined drop that fills from below: a known share, or a slow swell while checking.
class FillDrop extends StatefulWidget {
  const FillDrop({super.key, this.value, this.width = 24});

  final double? value;
  final double width;

  @override
  State<FillDrop> createState() => _FillDropState();
}

class _FillDropState extends State<FillDrop>
    with SingleTickerProviderStateMixin {
  late final swell = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (calm(context) || widget.value != null) {
      swell.stop();
    } else if (!swell.isAnimating) {
      swell.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    swell.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Drop(hollow: true, width: widget.width),
      AnimatedBuilder(
        animation: swell,
        builder: (context, child) => ClipRect(
          clipper: _FromBelow(
            widget.value ??
                (calm(context)
                    ? .6
                    : .18 + .76 * Curves.easeInOut.transform(swell.value)),
          ),
          child: child,
        ),
        child: Drop(width: widget.width),
      ),
    ],
  );
}

class _FromBelow extends CustomClipper<Rect> {
  const _FromBelow(this.share);
  final double share;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    0,
    size.height * (1 - share.clamp(0.0, 1.0)),
    size.width,
    size.height,
  );
  @override
  bool shouldReclip(_FromBelow old) => old.share != share;
}

/// Clips a picture so that only the received share, counted from below, shows colour.
class RisingClip extends StatelessWidget {
  const RisingClip({super.key, required this.share, required this.child});
  final double share;
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      ClipRect(clipper: _FromBelow(share), child: child);
}

/// The water line on top of the received part.
class WaveLine extends StatefulWidget {
  const WaveLine({super.key, required this.color, this.moving = true});
  final Color color;
  final bool moving;
  @override
  State<WaveLine> createState() => _WaveLineState();
}

class _WaveLineState extends State<WaveLine>
    with SingleTickerProviderStateMixin {
  late final flow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  void sync() {
    if (widget.moving && !calm(context)) {
      if (!flow.isAnimating) flow.repeat();
    } else {
      flow.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(WaveLine old) {
    super.didUpdateWidget(old);
    sync();
  }

  @override
  void dispose() {
    flow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: const Size(double.infinity, 16),
      painter: _WavePainter(flow, widget.color),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.flow, this.color) : super(repaint: flow);
  final Animation<double> flow;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    const length = 74.0;
    final path = Path();
    for (var x = 0.0; x <= size.width + 4; x += 4) {
      final y =
          size.height / 2 +
          math.sin((x / length - flow.value) * 2 * math.pi) * 2.4;
      x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color;
}

/// The app's own logo, the same drawing as the launcher icon.
class FetchyMark extends StatelessWidget {
  const FetchyMark({super.key, this.size = 56});
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _MarkPainter());
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 108);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 108, 108),
        const Radius.circular(24),
      ),
      Paint()..color = const Color(0xff0a6bff),
    );
    canvas.drawPath(
      Path()
        ..moveTo(67, 14)
        ..cubicTo(85, 25, 67, 58, 45, 72)
        ..cubicTo(23, 86, 17, 70, 29, 48)
        ..cubicTo(40, 27, 56, 8, 67, 14)
        ..close(),
      Paint()
        ..shader = Gradient.linear(
          const Offset(26, 16),
          const Offset(67, 69),
          const [Color(0xffa8e6ff), Color(0xff1261f1)],
        ),
    );
    final front = Path()
      ..moveTo(82, 42)
      ..cubicTo(98, 54, 77, 83, 52, 95)
      ..cubicTo(28, 106, 24, 87, 38, 67)
      ..cubicTo(53, 47, 72, 34, 82, 42)
      ..close();
    canvas.drawPath(
      front,
      Paint()
        ..shader = Gradient.linear(
          const Offset(34, 88),
          const Offset(83, 43),
          const [Color(0xff96ddfe), Color(0xff9678f6), Color(0xfff99acf)],
          const [0, .5, 1],
        ),
    );
    canvas.drawPath(
      front,
      Paint()
        ..color = const Color(0x99ffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}

/// One drop above still water, for the first run and the empty library.
class DropArt extends StatelessWidget {
  const DropArt({super.key, this.size = 220});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _DropArtPainter(Tone.of(context).blue),
  );
}

class _DropArtPainter extends CustomPainter {
  const _DropArtPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 220);
    for (final (width, alpha) in [(200.0, .12), (128.0, .24), (60.0, .42)]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(110, 172),
          width: width,
          height: width * .24,
        ),
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    canvas.translate(77, 32);
    canvas.scale(1.1);
    canvas.drawPath(
      dropPath(),
      Paint()
        ..shader = Gradient.linear(
          const Offset(12, 10),
          const Offset(46, 80),
          const [Color(0xffa8e6ff), Color(0xff1f74fb)],
        ),
    );
  }

  @override
  bool shouldRepaint(_DropArtPainter old) => old.color != color;
}

/// A picture from this device or from the site, with a quiet stand-in when there is none.
class MediaCover extends StatelessWidget {
  const MediaCover({
    super.key,
    this.source,
    this.icon = Icons.movie_outlined,
    this.radius = 0,
    this.fit = BoxFit.cover,
    this.onImageReady,
  });

  final String? source;
  final IconData icon;
  final double radius;
  final BoxFit fit;
  final VoidCallback? onImageReady;

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final fallback = ColoredBox(
      color: tone.panel2,
      child: LayoutBuilder(
        builder: (context, box) => Center(
          child: Icon(
            icon,
            size: (box.biggest.shortestSide * .34).clamp(16.0, 46.0),
            color: tone.muted.withValues(alpha: .6),
          ),
        ),
      ),
    );
    final path = source ?? '';
    Widget child = fallback;
    if (path.startsWith('/')) {
      child = Image.file(
        File(path),
        fit: fit,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (path.isNotEmpty) {
      child = Image.network(
        path,
        fit: fit,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        frameBuilder: (_, child, frame, _) {
          if (frame == null) return ColoredBox(color: tone.panel2);
          if (onImageReady != null) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => onImageReady?.call(),
            );
          }
          return child;
        },
        errorBuilder: (_, _, _) => fallback,
      );
    }
    child = SizedBox.expand(child: child);
    return radius == 0
        ? ClipRect(child: child)
        : ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
  }
}

/// Service logo in its own colour on a plain square; a letter where there is no logo.
class ServiceMark extends StatelessWidget {
  const ServiceMark(this.service, {super.key, this.size = 36});
  final Service service;
  final double size;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final color = !tone.dark
        ? service.color
        : service.deep
        ? Colors.white
        : Color.lerp(service.color, Colors.white, .3)!;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tone.dark ? tone.panel2 : Colors.white,
        borderRadius: BorderRadius.circular(size * .3),
        border: Border.all(color: tone.line),
      ),
      child: service.logo
          ? Image.asset(
              'assets/platform/${service.id}.png',
              width: size * .5,
              height: size * .5,
              color: color,
              excludeFromSemantics: true,
            )
          : ExcludeSemantics(
              child: Text(
                service.name.characters.first,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  color: color,
                  fontSize: size * .42,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ),
    );
  }
}

/// White logo and length along the bottom of a saved picture, on a soft shade.
class TileFoot extends StatelessWidget {
  const TileFoot({
    super.key,
    this.service,
    this.text = '',
    this.strong = false,
    this.plain = false,
  });
  final Service? service;
  final String text;
  final bool strong;

  /// No picture above: grey on the bare tile instead of white on a shade.
  final bool plain;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(7, 16, 7, 6),
    decoration: plain
        ? null
        : const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x00000000), Color(0x80000000)],
            ),
          ),
    child: Row(
      children: [
        if (service?.logo == true)
          Image.asset(
            'assets/platform/${service!.id}.png',
            width: 13,
            height: 13,
            color: plain ? Tone.of(context).muted : Colors.white,
            excludeFromSemantics: true,
          ),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.15),
            style: TextStyle(
              color: plain ? Tone.of(context).muted : Colors.white,
              fontSize: strong ? 13 : 12,
              height: 1.2,
              fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

/// The small grey line under a title: service, size, state.
class SubLine extends StatelessWidget {
  const SubLine(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 13,
      height: 1.4,
      color: color ?? Tone.of(context).muted,
    ),
  );
}

enum Look { main, plain, red }

/// The one button shape of the app. Blue is kept for the step that matters.
class Btn extends StatelessWidget {
  const Btn(
    this.label,
    this.onPressed, {
    super.key,
    this.look = Look.plain,
    this.icon,
  });
  final String label;
  final VoidCallback? onPressed;
  final Look look;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final (back, front) = switch (look) {
      Look.main => (Tone.main, Colors.white),
      Look.red => (tone.badPanel, tone.bad),
      Look.plain => (tone.panel2, tone.ink),
    };
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: back,
        foregroundColor: front,
        disabledBackgroundColor: back.withValues(alpha: .45),
        disabledForegroundColor: front.withValues(alpha: .5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: Theme.of(context).textTheme.labelLarge?.fontFamily,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rows that belong together, on one soft panel.
class Rows extends StatelessWidget {
  const Rows(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return Material(
      color: tone.panel,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const Divider(indent: 16),
            child,
          ],
        ],
      ),
    );
  }
}

class RowTile extends StatelessWidget {
  const RowTile(
    this.title, {
    super.key,
    this.sub,
    this.subWidget,
    this.value,
    this.icon,
    this.leading,
    this.onTap,
    this.danger = false,
    this.picked,
    this.trailing,
  });
  final String title;
  final String? sub;
  final Widget? subWidget;
  final String? value;
  final IconData? icon;
  final Widget? leading;
  final VoidCallback? onTap;
  final bool danger;

  /// Null for a row that leads somewhere, true or false for one choice out of many.
  final bool? picked;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    final end =
        trailing ??
        (picked == true
            ? Icon(Icons.check_rounded, color: tone.blue, size: 24)
            : picked == null && onTap != null
            ? Icon(Icons.chevron_right_rounded, color: tone.muted, size: 20)
            : null);
    return Semantics(
      button: onTap != null,
      selected: picked,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
            child: Row(
              children: [
                if (icon != null || leading != null) ...[
                  leading ??
                      Icon(icon, size: 22, color: danger ? tone.bad : tone.ink),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          color: danger ? tone.bad : tone.ink,
                        ),
                      ),
                      if (sub != null)
                        Text(
                          sub!,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: tone.muted,
                          ),
                        ),
                      ?subWidget,
                    ],
                  ),
                ),
                if (value != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .42,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        value!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: TextStyle(fontSize: 14, color: tone.muted),
                      ),
                    ),
                  ),
                if (end != null) ...[const SizedBox(width: 6), end],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Grows and shrinks with its child, unless motion is turned off.
class Smooth extends StatelessWidget {
  const Smooth({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => calm(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: child,
        );
}

/// Endless progress line; stands still when motion is turned off.
class PageLine extends StatelessWidget {
  const PageLine(this.on, {super.key});
  final bool on;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 2,
    child: on
        ? LinearProgressIndicator(
            minHeight: 2,
            value: calm(context) ? .4 : null,
          )
        : null,
  );
}

class SwitchRow extends StatelessWidget {
  const SwitchRow(
    this.title,
    this.value,
    this.onChanged, {
    super.key,
    this.sub,
  });
  final String title;
  final String? sub;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return MergeSemantics(
      child: RowTile(
        title,
        sub: sub,
        onTap: () => onChanged(!value),
        trailing: Switch(
          value: value,
          onChanged: onChanged,
          thumbColor: const WidgetStatePropertyAll(Colors.white),
          thumbIcon: const WidgetStatePropertyAll(Icon(null)),
          activeTrackColor: Tone.main,
          inactiveTrackColor: tone.dark
              ? const Color(0xff44484d)
              : const Color(0xffced2d6),
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
    );
  }
}

/// Two or three choices side by side.
class Segments<T> extends StatelessWidget {
  const Segments(this.options, this.value, this.onChanged, {super.key});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tone.panel,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final option in options.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: option.key == value,
                child: Material(
                  color: option.key == value
                      ? (tone.dark ? const Color(0xff35383d) : tone.ground)
                      : Colors.transparent,
                  elevation: option.key == value && !tone.dark ? 1 : 0,
                  shadowColor: Colors.black26,
                  borderRadius: BorderRadius.circular(11),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onChanged(option.key),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      child: Text(
                        option.value,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: option.key == value ? tone.ink : tone.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class Chips<T> extends StatelessWidget {
  const Chips(this.options, this.value, this.onChanged, {super.key});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        spacing: 2,
        children: [
          for (final option in options.entries)
            Semantics(
              button: true,
              selected: option.key == value,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => onChanged(option.key),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: option.key == value ? tone.panel2 : null,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        option.value,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          fontWeight: option.key == value
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: option.key == value ? tone.ink : tone.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Title, scrolling body and fixed buttons of every bottom sheet.
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.title,
    this.sub,
    this.leading,
    this.children = const [],
    this.footer = const [],
    this.onClose,
    this.titleSize = 20,
  });
  final String title;
  final String? sub;
  final Widget? leading;
  final List<Widget> children;
  final List<Widget> footer;
  final VoidCallback? onClose;
  final double titleSize;
  @override
  Widget build(BuildContext context) {
    final tone = Tone.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          top: 8,
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 10),
              child: Row(
                children: [
                  if (leading != null) ...[leading!, const SizedBox(width: 12)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: titleSize,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                              letterSpacing: -.4,
                            ),
                          ),
                        ),
                        if (sub != null)
                          Text(
                            sub!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: tone.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    onPressed: onClose ?? () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            if (children.isNotEmpty)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            if (footer.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: footer,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Section title inside a page.
class Head extends StatelessWidget {
  const Head(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 18, trailing == null ? 20 : 12, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -.2,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class Nothing extends StatelessWidget {
  const Nothing(this.title, this.detail, {super.key});
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(28, 34, 28, 34),
    child: Column(
      children: [
        if (title.isNotEmpty)
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
        const SizedBox(height: 4),
        Text(
          detail,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            height: 1.5,
            color: Tone.of(context).muted,
          ),
        ),
      ],
    ),
  );
}

String durationLabel(dynamic value) {
  final seconds = value is num ? value.toInt() : 0;
  if (seconds <= 0) return '';
  final m = seconds ~/ 60;
  return '${m ~/ 60 > 0 ? '${m ~/ 60}:' : ''}${m ~/ 60 > 0 ? (m % 60).toString().padLeft(2, '0') : m}:${(seconds % 60).toString().padLeft(2, '0')}';
}
