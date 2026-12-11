import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import 'bp.dart';

/// Colours for blood pressure charts. Validated with the data-viz palette checker
/// (systolic/diastolic: CVD ΔE 26.6 light / 27.5 dark). Text never uses series colours.
class BpColors {
  final Color sys, dia, pulse, grid, ref, ink, muted, surface;
  const BpColors._(this.sys, this.dia, this.pulse, this.grid, this.ref, this.ink, this.muted, this.surface);

  static const light = BpColors._(
    Color(0xFF257DE0),
    Color(0xFFF47230),
    Color(0xFF00B894),
    Color(0xFFE6E9EC),
    Color(0xFF9C9C9C),
    Color(0xFF191919),
    Color(0xFF666666),
    Color(0xFFFFFFFF),
  );
  static const dark = BpColors._(
    Color(0xFF338CED),
    Color(0xFFE76624),
    Color(0xFF00A888),
    Color(0xFF2A3942),
    Color(0xFF6B7780),
    Color(0xFFEFEFEF),
    Color(0xFF9C9C9C),
    Color(0xFF1A262D),
  );

  static BpColors of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// Status colours for BP categories (reserved: always shown with an icon and a label).
Color bpStatusColor(BpCategory c) => switch (c) {
  BpCategory.normal => const Color(0xFF0AAC23),
  BpCategory.low || BpCategory.elevated => const Color(0xFFFBB315),
  BpCategory.stage1 => const Color(0xFFF18A59),
  _ => const Color(0xFFDC3C3D),
};

IconData bpStatusIcon(BpCategory c) => switch (c) {
  BpCategory.normal => Icons.check_circle_rounded,
  BpCategory.low || BpCategory.elevated => Icons.info_rounded,
  BpCategory.stage1 => Icons.warning_amber_rounded,
  BpCategory.stage2 => Icons.error_rounded,
  BpCategory.crisis => Icons.report_rounded,
};

/// Which numbers a chart shows.
enum BpSeries { pressure, pulse }

/// Line chart over [from]–[to]: systolic + diastolic (with dashed 130 / 80 mmHg guides), or pulse.
/// One y-axis. Lines are 2px, dots 6px with a surface ring, recessive grid.
class BpChartPainter extends CustomPainter {
  final List<BpReading> readings; // oldest first
  final DateTime from, to;
  final BpSeries series;
  final BpColors colors;
  final int? selected; // index into readings (tooltip crosshair)
  final double textScale;
  final String? fontFamily; // the app's font (a CustomPainter does not inherit it)

  BpChartPainter({
    required this.readings,
    required this.from,
    required this.to,
    required this.series,
    required this.colors,
    this.selected,
    this.textScale = 1,
    this.fontFamily,
  });

  static const leftAxis = 30.0, rightPad = 30.0, topPad = 8.0, bottomAxis = 18.0;

  List<BpReading> get _pts => series == BpSeries.pulse ? readings.where((r) => r.pulse > 0).toList() : readings;

  ({double lo, double hi, double step}) get _scale {
    final pts = _pts;
    final values = <int>[
      for (final r in pts) ...(series == BpSeries.pulse ? [r.pulse] : [r.sys, r.dia]),
      if (series == BpSeries.pressure) ...[130, 80],
    ];
    if (values.isEmpty) return (lo: 60, hi: 160, step: 20);
    var lo = ((values.reduce(math.min) - 5) / 10).floor() * 10.0;
    var hi = ((values.reduce(math.max) + 5) / 10).ceil() * 10.0;
    if (hi - lo < 40) hi = lo + 40;
    return (lo: lo, hi: hi, step: hi - lo > 100 ? 20 : 10);
  }

  double xFor(DateTime t, Size size) {
    final start = DateTime(from.year, from.month, from.day).millisecondsSinceEpoch;
    final end = DateTime(to.year, to.month, to.day + 1).millisecondsSinceEpoch;
    final w = size.width - leftAxis - rightPad;
    return leftAxis + (t.millisecondsSinceEpoch - start) / (end - start) * w;
  }

  double yFor(num v, Size size) {
    final s = _scale;
    final h = size.height - topPad - bottomAxis;
    return topPad + h - (v - s.lo) / (s.hi - s.lo) * h;
  }

  /// Index of the reading nearest to [dx], for the tooltip.
  int? nearest(double dx, Size size) {
    final pts = _pts;
    if (pts.isEmpty) return null;
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < pts.length; i++) {
      final d = (xFor(pts[i].at, size) - dx).abs();
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return readings.indexOf(pts[best]);
  }

  TextPainter _text(String s, double size, Color color, {FontWeight w = FontWeight.w400}) => TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontSize: size * textScale, color: color, fontWeight: w, fontFamily: fontFamily),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final s = _scale;
    final left = leftAxis, right = size.width - rightPad, top = topPad, bottom = size.height - bottomAxis;
    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    for (var v = s.lo; v <= s.hi + 0.1; v += s.step) {
      final y = yFor(v, size);
      canvas.drawLine(Offset(left, y), Offset(right, y), grid);
      final t = _text(v.toInt().toString(), 10, colors.muted);
      t.paint(canvas, Offset(left - t.width - 5, y - t.height / 2));
    }
    // Date ticks (at most ~6).
    final days = DateTime(to.year, to.month, to.day).difference(DateTime(from.year, from.month, from.day)).inDays + 1;
    final every = math.max(1, (days / 6).ceil());
    var lastRight = -1e9;
    for (var i = 0; i < days; i += every) {
      final d = DateTime(from.year, from.month, from.day + i, 12);
      final t = _text(days <= 7 ? DateFormat('EEE d').format(d) : DateFormat('d MMM').format(d), 10, colors.muted);
      final x = (xFor(d, size) - t.width / 2).clamp(left, right - t.width);
      if (x < lastRight + 6) continue;
      t.paint(canvas, Offset(x, bottom + 4));
      lastRight = x + t.width;
    }
    // Guides: 130 and 80 mmHg (high-BP thresholds), dashed and labelled at the right.
    if (series == BpSeries.pressure) {
      final dash = Paint()
        ..color = colors.ref
        ..strokeWidth = 1;
      for (final g in [130, 80]) {
        final y = yFor(g, size);
        for (var x = left; x < right; x += 7) {
          canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, right), y), dash);
        }
        final t = _text('$g', 9.5, colors.muted);
        t.paint(canvas, Offset(right + 4, y - t.height / 2));
      }
    }
    final pts = _pts;
    if (pts.isEmpty) {
      final t = _text('No readings in this period', 12, colors.muted);
      t.paint(canvas, Offset((left + right - t.width) / 2, (top + bottom - t.height) / 2));
      return;
    }
    void line(int Function(BpReading) value, Color color) {
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final o = Offset(xFor(pts[i].at, size), yFor(value(pts[i]), size));
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
      if (pts.length <= 90) {
        for (final r in pts) {
          final o = Offset(xFor(r.at, size), yFor(value(r), size));
          canvas.drawCircle(o, 4, Paint()..color = colors.surface);
          canvas.drawCircle(o, 3, Paint()..color = color);
        }
      }
    }

    if (series == BpSeries.pressure) {
      line((r) => r.dia, colors.dia);
      line((r) => r.sys, colors.sys);
    } else {
      line((r) => r.pulse, colors.pulse);
    }

    // Crosshair + tooltip for the selected reading.
    final sel = selected;
    if (sel != null && sel >= 0 && sel < readings.length && (series == BpSeries.pressure || readings[sel].pulse > 0)) {
      final r = readings[sel];
      final x = xFor(r.at, size);
      canvas.drawLine(
        Offset(x, top),
        Offset(x, bottom),
        Paint()
          ..color = colors.muted
          ..strokeWidth = 1,
      );
      final label = series == BpSeries.pressure
          ? '${r.sys}/${r.dia} mmHg · ${DateFormat('EEE d MMM, h:mm a').format(r.at)}'
          : '${r.pulse} bpm · ${DateFormat('EEE d MMM, h:mm a').format(r.at)}';
      final t = _text(label, 11, colors.ink, w: FontWeight.w600);
      final bx = (x - t.width / 2 - 8).clamp(0.0, size.width - t.width - 16);
      final box = RRect.fromRectAndRadius(Rect.fromLTWH(bx, top, t.width + 16, t.height + 10), const Radius.circular(8));
      canvas.drawRRect(box, Paint()..color = colors.surface);
      canvas.drawRRect(
        box,
        Paint()
          ..color = colors.grid
          ..style = PaintingStyle.stroke,
      );
      t.paint(canvas, Offset(bx + 8, top + 5));
    }
  }

  @override
  bool shouldRepaint(BpChartPainter old) =>
      old.readings != readings || old.selected != selected || old.colors != colors || old.from != from || old.to != to || old.series != series;
}

/// Legend for the pressure chart: colour mark + name in ink (identity is never colour alone).
class BpLegend extends StatelessWidget {
  final BpColors colors;
  final bool pulse;
  final double fontSize;
  const BpLegend({super.key, required this.colors, this.pulse = false, this.fontSize = 12});

  @override
  Widget build(BuildContext context) {
    Widget item(Color c, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 3,
          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 6),
        Text(
          t,
          style: TextStyle(fontSize: fontSize, color: colors.ink),
        ),
      ],
    );
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!pulse) ...[item(colors.sys, 'Systolic (top)'), item(colors.dia, 'Diastolic (bottom)')],
        if (pulse) item(colors.pulse, 'Pulse'),
        if (!pulse)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 14,
                child: Text('- -', style: TextStyle(fontSize: 11, color: colors.ref, height: 1)),
              ),
              const SizedBox(width: 4),
              Text(
                '130 / 80 guide',
                style: TextStyle(fontSize: fontSize, color: colors.muted),
              ),
            ],
          ),
      ],
    );
  }
}

/// Interactive chart for the app: tap or drag to see a reading.
class BpChart extends StatefulWidget {
  final List<BpReading> readings;
  final DateTime from, to;
  final BpSeries series;
  final double height;
  const BpChart({super.key, required this.readings, required this.from, required this.to, required this.series, this.height = 200});

  @override
  State<BpChart> createState() => _BpChartState();
}

class _BpChartState extends State<BpChart> {
  int? selected;

  @override
  Widget build(BuildContext context) {
    final colors = BpColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, widget.height);
        final painter = BpChartPainter(
          readings: widget.readings,
          from: widget.from,
          to: widget.to,
          series: widget.series,
          colors: colors,
          selected: selected,
          fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
        );
        void pick(Offset p) => setState(() => selected = painter.nearest(p.dx, size));
        return Semantics(
          label: widget.series == BpSeries.pressure ? 'Blood pressure chart. The readings list below has every value.' : 'Pulse chart.',
          child: GestureDetector(
            onTapDown: (d) => pick(d.localPosition),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            onHorizontalDragEnd: (_) => setState(() => selected = null),
            onTapUp: (_) => Future.delayed(const Duration(seconds: 3), () {
              if (mounted) setState(() => selected = null);
            }),
            child: CustomPaint(size: size, painter: painter),
          ),
        );
      },
    );
  }
}
