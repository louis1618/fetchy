import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'services.dart';
import 'theme.dart';

export 'services.dart';

/// What kind of file a drop carries. The shape says it, never the colour alone.
enum Glyph { none, video, image, audio, ok, no }

enum DropLook { solid, hollow, white }

bool calm(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// The coloured drop that stands for "a file from this service".
class Drop extends StatelessWidget {
  const Drop(
    this.service, {
    super.key,
    this.glyph = Glyph.none,
    this.width = 26,
    this.look = DropLook.solid,
    this.onDark,
  });

  final Service service;
  final Glyph glyph;
  final double width;
  final DropLook look;

  /// Near-black service colours turn light on a dark ground.
  final bool? onDark;

  @override
  Widget build(BuildContext context) {
    final flip = service.deep && (onDark ?? Tone.of(context).dark);
    return CustomPaint(
      size: Size(width, width * 1.4),
      painter: _DropPainter(
        flip ? const Color(0xfff3f4f1) : service.color,
        flip ? const Color(0xff15171a) : Colors.white,
        glyph,
        look,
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
  const _DropPainter(this.body, this.mark, this.glyph, this.look);

  final Color body;
  final Color mark;
  final Glyph glyph;
  final DropLook look;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 60, size.height / 84);
    final path = dropPath();
    if (look == DropLook.hollow) {
      canvas.drawPath(
        path,
        Paint()
          ..color = body
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      return;
    }
    final white = look == DropLook.white;
    canvas.drawPath(path, Paint()..color = white ? Colors.white : body);
    final ink = Paint()..color = white ? Tone.day.dock : mark;
    switch (glyph) {
      case Glyph.none:
        break;
      case Glyph.video:
        canvas.drawPath(_poly([22, 40, 22, 66, 44, 53]), ink);
      case Glyph.image:
        canvas.drawPath(_poly([12, 66, 25, 47, 34, 59, 39, 53, 48, 66]), ink);
        canvas.drawCircle(const Offset(41, 42), 4.5, ink);
      case Glyph.audio:
        for (final (x, y, h) in [
          (16, 48, 12),
          (25, 40, 28),
          (34, 45, 18),
          (43, 50, 8),
        ]) {
          canvas.drawRect(
            Rect.fromLTWH(x.toDouble(), y.toDouble(), 5, h.toDouble()),
            ink,
          );
        }
      case Glyph.ok:
        canvas.drawPath(
          _poly([17, 52, 22, 47, 29, 54, 42, 40, 47, 45, 29, 63]),
          ink,
        );
      case Glyph.no:
        canvas.drawRect(const Rect.fromLTWH(27, 38, 6, 18), ink);
        canvas.drawRect(const Rect.fromLTWH(27, 60, 6, 6), ink);
    }
  }

  static Path _poly(List<double> points) {
    final path = Path()..moveTo(points[0], points[1]);
    for (var i = 2; i < points.length; i += 2) {
      path.lineTo(points[i], points[i + 1]);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(_DropPainter old) =>
      old.body != body ||
      old.mark != mark ||
      old.glyph != glyph ||
      old.look != look;
}

/// An outlined drop that fills from below: a known share, or a slow swell while checking.
class FillDrop extends StatefulWidget {
  const FillDrop(this.service, {super.key, this.value, this.width = 26});

  final Service service;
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
      Drop(widget.service, look: DropLook.hollow, width: widget.width),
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
        child: Drop(widget.service, width: widget.width),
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
          math.sin((x / length - flow.value) * 2 * math.pi) * 3.6;
      x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color;
}

/// The app's own mark: a lime square with the blue drop.
class FetchyMark extends StatelessWidget {
  const FetchyMark({super.key, this.size = 64});
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _MarkPainter());
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 100, 100),
        const Radius.circular(24),
      ),
      Paint()..color = Tone.lime,
    );
    canvas.drawPath(
      Path()
        ..moveTo(50, 12)
        ..relativeCubicTo(18, 22, 28, 35, 28, 51)
        ..arcToPoint(const Offset(22, 63), radius: const Radius.circular(28))
        ..relativeCubicTo(0, -16, 10, -29, 28, -51)
        ..close(),
      Paint()..color = Tone.day.dock,
    );
    canvas.drawPath(
      _DropPainter._poly([42, 48, 42, 76, 66, 62]),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}

/// First-run and empty-library picture: a drop falling into a filling cell.
class HelloArt extends StatelessWidget {
  const HelloArt({super.key, this.wide = false});

  /// The wide crop is used inside the empty library.
  final bool wide;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _HelloPainter(
      wide
          ? const Rect.fromLTWH(0, 0, 390, 325)
          : const Rect.fromLTWH(75, -10, 240, 310),
    ),
  );
}

class _HelloPainter extends CustomPainter {
  const _HelloPainter(this.view);
  final Rect view;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = Tone.hello);
    final scale = math.min(size.width / view.width, size.height / view.height);
    canvas.translate(
      (size.width - view.width * scale) / 2,
      (size.height - view.height * scale) / 2,
    );
    canvas.scale(scale);
    canvas.translate(-view.left, -view.top);
    final cell = RRect.fromRectAndRadius(
      const Rect.fromLTWH(105, 112, 180, 180),
      const Radius.circular(26),
    );
    canvas.drawRRect(cell, Paint()..color = const Color(0xff0f338f));
    Path surface() {
      final path = Path()..moveTo(105, 205);
      for (var i = 0; i < 4; i++) {
        path.relativeQuadraticBezierTo(22.5, i.isEven ? -12 : 12, 45, 0);
      }
      return path;
    }

    canvas.save();
    canvas.clipRRect(cell);
    canvas.clipPath(
      surface()
        ..lineTo(285, 292)
        ..lineTo(105, 292)
        ..close(),
    );
    canvas.translate(105, 112);
    canvas.scale(.6);
    _sea(canvas);
    canvas.restore();
    canvas.drawPath(
      surface(),
      Paint()
        ..color = Tone.pink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
    canvas.translate(160, 14);
    canvas.drawPath(
      Path()
        ..moveTo(35, 5)
        ..relativeCubicTo(20, 25, 32, 40, 32, 58)
        ..arcToPoint(const Offset(3, 63), radius: const Radius.circular(32))
        ..cubicTo(3, 45, 15, 30, 35, 5)
        ..close(),
      Paint()..color = Tone.pink,
    );
    canvas.drawPath(
      _DropPainter._poly([26, 47, 26, 79, 53, 63]),
      Paint()..color = Colors.white,
    );
  }

  void _sea(Canvas canvas) {
    Paint wash(Rect area, List<Color> colors) => Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      ).createShader(area);
    const sky = Rect.fromLTWH(0, 0, 300, 164);
    const sea = Rect.fromLTWH(0, 164, 300, 136);
    canvas.drawRect(
      sky,
      wash(sky, const [
        Color(0xff4a4d83),
        Color(0xffd97f7c),
        Color(0xffffc58c),
      ]),
    );
    canvas.drawCircle(
      const Offset(198, 150),
      34,
      Paint()..color = const Color(0xfffff1cf),
    );
    canvas.drawRect(
      sea,
      wash(sea, const [Color(0xffe79a86), Color(0xff2d5876)]),
    );
    final glint = Paint()..color = const Color(0xd9ffe9bd);
    canvas.drawPath(
      _DropPainter._poly([168, 172, 228, 172, 220, 177, 176, 177]),
      glint,
    );
    canvas.drawPath(
      _DropPainter._poly([158, 186, 238, 186, 224, 191, 170, 191]),
      glint,
    );
    canvas.drawPath(
      _DropPainter._poly([150, 204, 246, 204, 226, 210, 166, 210]),
      glint,
    );
    final boat = Paint()..color = const Color(0xff22334f);
    canvas.drawPath(
      _DropPainter._poly([58, 160, 64, 172, 98, 172, 106, 160]),
      boat,
    );
    canvas.drawPath(_DropPainter._poly([80, 156, 80, 112, 104, 152]), boat);
    Path front(double lift) {
      final path = Path()..moveTo(0, 246 + lift);
      for (var i = 0; i < 3; i++) {
        path.relativeQuadraticBezierTo(50, i.isEven ? -20 : 20, 100, 0);
      }
      return path;
    }

    canvas.drawPath(
      front(0)
        ..lineTo(300, 300)
        ..lineTo(0, 300)
        ..close(),
      Paint()..color = const Color(0xff17405f),
    );
    canvas.drawPath(
      front(3),
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7,
    );
  }

  @override
  bool shouldRepaint(_HelloPainter old) => old.view != view;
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

/// Square service mark: the bundled logo where there is one, a letter otherwise.
class ServiceMark extends StatelessWidget {
  const ServiceMark(this.service, {super.key, this.size = 38});
  final Service service;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: service.color,
      borderRadius: BorderRadius.circular(size * .31),
      border: service.deep && Tone.of(context).dark
          ? Border.all(color: const Color(0xff4a4f55))
          : null,
    ),
    child: service.logo
        ? Image.asset(
            'assets/platform/${service.id}.png',
            width: size * .56,
            height: size * .56,
            color: Colors.white,
            excludeFromSemantics: true,
          )
        : ExcludeSemantics(
            child: Text(
              service.name.characters.first,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * .42,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
          ),
  );
}

/// The small white badge that keeps a saved file's origin.
class SourceBadge extends StatelessWidget {
  const SourceBadge(this.service, this.glyph, {super.key, this.label});
  final Service service;
  final Glyph glyph;
  final String? label;
  @override
  Widget build(BuildContext context) => Container(
    height: 23,
    padding: const EdgeInsets.only(left: 5, right: 7),
    decoration: BoxDecoration(
      color: const Color(0xf0ffffff),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Drop(service, glyph: glyph, width: 12, onDark: false),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label ?? service.name,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            textScaler: MediaQuery.textScalerOf(context)
                .clamp(maxScaleFactor: 1.15),
            style: const TextStyle(
              color: Color(0xff15171a),
              fontSize: 12,
              height: 1.2,
              letterSpacing: -.2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Service name with its drop, used in lists and headers.
class SourceLine extends StatelessWidget {
  const SourceLine(
    this.service,
    this.glyph,
    this.text, {
    super.key,
    this.color,
    this.onDark,
  });
  final Service service;
  final Glyph glyph;
  final String text;
  final Color? color;
  final bool? onDark;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Drop(service, glyph: glyph, width: 12, onDark: onDark),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: color ?? Tone.of(context).muted,
          ),
        ),
      ),
    ],
  );
}

enum Look { lime, blue, plain, red }

/// The one button shape of the app. Lime is kept for "save" and "start".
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
      Look.lime => (Tone.lime, Tone.onLime),
      Look.blue => (tone.dock, Colors.white),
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
          if (icon != null) ...[Icon(icon, size: 21), const SizedBox(width: 8)],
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
      borderRadius: BorderRadius.circular(18),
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
                      Icon(icon, size: 23, color: danger ? tone.bad : tone.ink),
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
          activeTrackColor: tone.dock,
          inactiveTrackColor: tone.dark
              ? const Color(0xff4a4f55)
              : const Color(0xffc9ccc4),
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
                      ? (tone.dark ? const Color(0xff3a3f45) : tone.ground)
                      : Colors.transparent,
                  elevation: option.key == value && !tone.dark ? 1 : 0,
                  shadowColor: Colors.black38,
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
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
      child: Row(
        spacing: 6,
        children: [
          for (final option in options.entries)
            Semantics(
              button: true,
              selected: option.key == value,
              child: Material(
                color: option.key == value ? tone.ink : tone.panel,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onChanged(option.key),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    child: Text(
                      option.value,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: option.key == value ? tone.ground : tone.muted,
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
                              fontWeight: FontWeight.w800,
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
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -.3,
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
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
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

Glyph glyphOf(dynamic kind) => switch ('$kind'.split('/').first) {
  'image' => Glyph.image,
  'audio' => Glyph.audio,
  'video' => Glyph.video,
  _ => Glyph.none,
};
