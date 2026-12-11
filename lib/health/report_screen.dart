import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../main.dart' show buildTheme;
import '../state.dart';
import 'bp.dart';
import 'bp_chart.dart';
import 'health_state.dart';

const double _pageW = 595, _pageH = 842, _m = 36; // A4 in points
const int _rowsFirst = 0, _rowsPerPage = 30;

/// Report for your doctor: pick a period, preview the A4 pages, then share or save the PDF / CSV.
class BpReportScreen extends StatefulWidget {
  const BpReportScreen({super.key});

  @override
  State<BpReportScreen> createState() => _BpReportScreenState();
}

class _BpReportScreenState extends State<BpReportScreen> {
  final h = HealthState.instance;
  int days = 30;
  DateTimeRange? custom;
  bool busy = false;
  final keys = <GlobalKey>[];

  BpStats get stats {
    if (custom != null) return BpStats.of(h.readings, custom!.start, custom!.end);
    return h.stats(days);
  }

  Future<List<Uint8List>> _pages() async {
    await Future<void>.delayed(const Duration(milliseconds: 50)); // let the preview paint
    final out = <Uint8List>[];
    for (final k in keys) {
      final b = k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2.6);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      out.add(bytes!.buffer.asUint8List());
    }
    return out;
  }

  String get _base {
    final s = stats.toJson();
    return 'BP-report-${s['from']}-to-${s['to']}';
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not make the report: $e')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pdf({required bool share}) => _run(() async {
    final path = await h.makePdf(await _pages(), fileName: '$_base.pdf');
    if (share) {
      await h.share(path, mime: 'application/pdf');
    } else {
      final r = await h.saveAs(path, mime: 'application/pdf');
      if (mounted && r == 'saved') ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PDF saved to your phone.')));
    }
  });

  Future<void> _csv() => _run(() async {
    final path = await h.makeCsv(stats);
    await h.share(path, mime: 'text/csv');
  });

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final name = AppState.instance.setting<String>('userName', '').trim();
    final pages = bpReportPages(s, all: h.readings, name: name, now: h.now());
    while (keys.length < pages.length) {
      keys.add(GlobalKey());
    }
    keys.removeRange(pages.length, keys.length);
    return Scaffold(
      appBar: AppBar(title: const Text('Report for your doctor')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final d in const [7, 14, 30, 90])
                  ChoiceChip(
                    label: Text('Last $d days'),
                    selected: custom == null && days == d,
                    onSelected: (_) => setState(() {
                      custom = null;
                      days = d;
                    }),
                  ),
                ChoiceChip(
                  label: Text(custom == null ? 'Choose dates' : '${DateFormat('d MMM').format(custom!.start)} – ${DateFormat('d MMM').format(custom!.end)}'),
                  selected: custom != null,
                  onSelected: (_) async {
                    final r = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: h.now(),
                      initialDateRange: custom ?? DateTimeRange(start: h.now().subtract(const Duration(days: 29)), end: h.now()),
                    );
                    if (r != null) setState(() => custom = r);
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              color: Theme.of(context).brightness == Brightness.light ? const Color(0xFFE9ECEF) : const Color(0xFF0F171C),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Material(
                          elevation: 1,
                          child: FittedBox(
                            child: RepaintBoundary(
                              key: keys[i],
                              child: SizedBox(width: _pageW, height: _pageH, child: pages[i]),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: busy
                  ? const SizedBox(height: 48, child: Center(child: CircularProgressIndicator()))
                  : Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                            onPressed: s.all.count == 0 ? null : () => _pdf(share: true),
                            icon: const Icon(Icons.share_rounded),
                            label: const Text('Share PDF'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          onPressed: s.all.count == 0 ? null : () => _pdf(share: false),
                          child: const Text('Save'),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          onPressed: s.all.count == 0 ? null : _csv,
                          child: const Text('CSV'),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ================================================================ report pages (A4, always light, print-friendly)

const _ink = Color(0xFF191919), _muted = Color(0xFF666666), _line = Color(0xFFE3E3E3);

TextStyle _t(double size, {Color color = _ink, FontWeight weight = FontWeight.w400}) =>
    TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1.3);

/// The report as A4 pages: summary + charts first, then every reading.
List<Widget> bpReportPages(BpStats s, {required List<BpReading> all, required String name, required DateTime now}) {
  final pages = <Widget>[_SummaryPage(stats: s, all: all, name: name, now: now)];
  final rows = s.readings;
  for (var i = _rowsFirst; i < rows.length || pages.length == 1; i += _rowsPerPage) {
    pages.add(_TablePage(rows: rows.skip(i).take(_rowsPerPage).toList(), continued: i > 0, page: pages.length + 1));
    if (rows.isEmpty) break;
  }
  return pages;
}

class _Paper extends StatelessWidget {
  final Widget child;
  final int page;
  const _Paper({required this.child, required this.page});

  @override
  Widget build(BuildContext context) => Theme(
    data: buildTheme(Brightness.light, fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily),
    child: DefaultTextStyle(
      style: Theme.of(context).textTheme.bodyMedium!.merge(_t(10)),
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(_m, _m, _m, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: child),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Text(
                    'Readings entered by the patient in DayMate. Categories follow the 2017 ACC/AHA adult guideline, for information only; not a diagnosis.',
                    style: _t(7.5, color: _muted),
                  ),
                ),
                const SizedBox(width: 12),
                Text('Page $page', style: _t(8, color: _muted)),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _SummaryPage extends StatelessWidget {
  final BpStats stats;
  final List<BpReading> all;
  final String name;
  final DateTime now;
  const _SummaryPage({required this.stats, required this.all, required this.name, required this.now});

  static const _weekday = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _weekdayFull = ['', 'Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final cmp = BpComparison.of(all, s);
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final df = DateFormat('d MMM yyyy');
    String avg(BpAverage a) => a.count == 0 ? '–' : '${a.text} mmHg';
    String pulse(BpAverage a) => a.pulse == 0 ? '–' : '${a.pulse.round()} bpm';
    String ext(BpReading? r) => r == null ? '–' : '${r.sys}/${r.dia}  ·  ${DateFormat('d MMM, h:mm a').format(r.at)}';
    Widget head(String t, {String unit = ''}) => Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text(
        '${t.toUpperCase()}${unit.isEmpty ? '' : '  $unit'}',
        style: _t(8, color: _muted, weight: FontWeight.w700),
      ),
    );
    Widget cell(String t, {bool bold = false, Color color = _ink, double size = 9, TextAlign align = TextAlign.left}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.2),
      child: Text(
        t,
        textAlign: align,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _t(size, color: color, weight: bold ? FontWeight.w700 : FontWeight.w400),
      ),
    );
    TableRow row(List<Widget> cells) => TableRow(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _line)),
      ),
      children: cells,
    );

    /// "11/8 mmHg higher in the morning", "4/3 mmHg lower than before", "about the same".
    String change(({int sys, int dia, int pulse})? d, String higher, String lower) {
      if (d == null) return 'Not enough readings to compare';
      if (d.sys.abs() <= 1 && d.dia.abs() <= 1) return 'About the same';
      final up = d.sys + d.dia >= 0;
      return '${bpDiffText(d)} mmHg  ·  ${up ? higher : lower}';
    }

    Widget compare(String title, String a, String b, String result) => Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        decoration: BoxDecoration(
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title.toUpperCase(),
              style: _t(7, color: _muted, weight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(a, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(8.5)),
            Text(b, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(8.5)),
            const SizedBox(height: 2),
            Text(result, maxLines: 2, style: _t(8.8, weight: FontWeight.w700)),
          ],
        ),
      ),
    );

    final prevLabel = '${DateFormat('d MMM').format(cmp.previous.from)}–${DateFormat('d MMM').format(cmp.previous.to)}';
    final mn = bpDiff(s.morning, s.night);
    final ext2 = cmp.weekdayExtremes;

    return _Paper(
      page: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Blood pressure report', style: _t(18, weight: FontWeight.w800)),
          Text('${name.isEmpty ? '' : '$name  ·  '}${df.format(s.from)} – ${df.format(s.to)}', style: _t(10.5, color: _muted)),
          Text('${s.all.count} readings on ${s.daysWithReadings} of ${s.days} days  ·  generated ${df.format(now)}', style: _t(8.5, color: _muted)),
          const SizedBox(height: 8),

          // ---- summary + categories side by side ----
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 13,
                child: Table(
                  columnWidths: const {0: FlexColumnWidth(1.25), 1: FlexColumnWidth(1.55), 2: FlexColumnWidth(0.6)},
                  children: [
                    TableRow(children: [head('Summary'), head('Blood pressure'), head('Pulse')]),
                    row([cell('Average, all (${s.all.count})'), cell(avg(s.all), bold: true), cell(pulse(s.all))]),
                    row([cell('Morning (${s.morning.count})'), cell(avg(s.morning), bold: true), cell(pulse(s.morning))]),
                    row([cell('Night (${s.night.count})'), cell(avg(s.night), bold: true), cell(pulse(s.night))]),
                    row([cell('Highest'), cell(ext(s.highest), bold: true), cell('')]),
                    row([cell('Lowest'), cell(ext(s.lowest), bold: true), cell('')]),
                    row([cell('Pulse range'), cell(s.pulseMin == null ? '–' : '${s.pulseMin}–${s.pulseMax} bpm', bold: true), cell('')]),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 9,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    head('Readings by category'),
                    for (final c in BpCategory.values)
                      if (s.categories[c]! > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 1.6),
                          child: Row(
                            children: [
                              Icon(bpStatusIcon(c), size: 10, color: bpStatusColor(c)),
                              const SizedBox(width: 4),
                              Expanded(child: Text(c.label, style: _t(9))),
                              Text('${s.categories[c]}  ·  ${(s.categories[c]! * 100 / s.all.count).round()}%', style: _t(9, weight: FontWeight.w700)),
                            ],
                          ),
                        ),
                    if (s.all.count == 0) Text('No readings in this period.', style: _t(9, color: _muted)),
                    const SizedBox(height: 3),
                    Text('Normal <120/80 · Elevated 120–129/<80 · Stage 1 130–139 or 80–89 · Stage 2 140+ or 90+', style: _t(7, color: _muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // ---- comparisons ----
          head('Comparisons', unit: '(mmHg)'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              compare('Morning vs night', 'Morning: ${s.morning.text}', 'Night: ${s.night.text}', change(mn, 'higher in the morning', 'lower in the morning')),
              const SizedBox(width: 6),
              compare(
                'This period vs the ${s.days} days before',
                'This period: ${s.all.text}',
                '$prevLabel: ${cmp.previous.all.text}',
                change(bpDiff(s.all, cmp.previous.all), 'higher than before', 'lower than before'),
              ),
              const SizedBox(width: 6),
              compare(
                'Start vs end of period',
                '${cmp.firstLabel}: ${cmp.firstWeek.text}',
                '${cmp.lastLabel}: ${cmp.lastWeek.text}',
                change(bpDiff(cmp.lastWeek, cmp.firstWeek), 'higher at the end', 'lower at the end'),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 13,
                child: Table(
                  columnWidths: const {
                    0: FlexColumnWidth(0.95),
                    1: FlexColumnWidth(0.55),
                    2: FlexColumnWidth(0.8),
                    3: FlexColumnWidth(0.8),
                    4: FlexColumnWidth(0.8),
                    5: FlexColumnWidth(0.6),
                    6: FlexColumnWidth(0.6),
                  },
                  children: [
                    TableRow(children: [head('Month'), head('Read.'), head('Average'), head('Morning'), head('Night'), head('Pulse'), head('Normal')]),
                    for (final m in cmp.months)
                      row([
                        cell(BpComparison.monthName(m)),
                        cell('${m.all.count}'),
                        cell(m.all.text, bold: true),
                        cell(m.morning.text),
                        cell(m.night.text),
                        cell(m.all.pulse == 0 ? '–' : '${m.all.pulse.round()}'),
                        cell('${m.normalPct}%'),
                      ]),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 9,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    head('Day to day'),
                    Text(
                      cmp.dayToDay == null
                          ? 'Not enough days to compare.'
                          : 'Daily average systolic changes by about ${cmp.dayToDay!.toStringAsFixed(1)} mmHg from one day to the next.',
                      style: _t(8.6),
                    ),
                    if (cmp.sysSd != null)
                      Text('Spread of readings (SD): ${cmp.sysSd!.toStringAsFixed(1)} / ${cmp.diaSd!.toStringAsFixed(1)} mmHg.', style: _t(8.6)),
                    if (ext2 != null)
                      Text(
                        'Highest on ${_weekdayFull[ext2.high]} (${cmp.weekdays[ext2.high]!.text}), lowest on ${_weekdayFull[ext2.low]} (${cmp.weekdays[ext2.low]!.text}).',
                        style: _t(8.6),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          head('By day of the week', unit: '(average mmHg · readings)'),
          Row(
            children: [
              for (var d = 1; d <= 7; d++)
                Expanded(
                  child: Container(
                    margin: EdgeInsets.only(right: d == 7 ? 0 : 4),
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    decoration: BoxDecoration(
                      border: Border.all(color: _line),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Column(
                      children: [
                        Text(
                          _weekday[d],
                          style: _t(7.5, color: _muted, weight: FontWeight.w700),
                        ),
                        Text(cmp.weekdays[d]!.text, style: _t(9, weight: FontWeight.w700)),
                        Text('${cmp.weekdays[d]!.count}', style: _t(7.5, color: _muted)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // ---- charts ----
          head('Blood pressure trend', unit: '(mmHg)'),
          const BpLegend(colors: BpColors.light, fontSize: 8.5),
          const SizedBox(height: 2),
          Expanded(
            flex: 7,
            child: CustomPaint(
              size: Size.infinite,
              painter: BpChartPainter(
                readings: s.readings,
                from: s.from,
                to: s.to,
                series: BpSeries.pressure,
                colors: BpColors.light,
                textScale: 0.8,
                fontFamily: font,
              ),
            ),
          ),
          const SizedBox(height: 4),
          head('Pulse', unit: '(bpm)'),
          Expanded(
            flex: 3,
            child: CustomPaint(
              size: Size.infinite,
              painter: BpChartPainter(
                readings: s.readings,
                from: s.from,
                to: s.to,
                series: BpSeries.pulse,
                colors: BpColors.light,
                textScale: 0.8,
                fontFamily: font,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TablePage extends StatelessWidget {
  final List<BpReading> rows;
  final bool continued;
  final int page;
  const _TablePage({required this.rows, required this.continued, required this.page});

  @override
  Widget build(BuildContext context) {
    Widget cell(String t, {bool bold = false, Color color = _ink}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Text(
        t,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _t(9.5, color: color, weight: bold ? FontWeight.w700 : FontWeight.w400),
      ),
    );
    Widget head(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text(
        t.toUpperCase(),
        style: _t(8, color: _muted, weight: FontWeight.w700),
      ),
    );
    return _Paper(
      page: page,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(continued ? 'All readings (continued)' : 'All readings', style: _t(13, weight: FontWeight.w800)),
          const SizedBox(height: 8),
          Table(
            columnWidths: const {
              0: FixedColumnWidth(74),
              1: FixedColumnWidth(56),
              2: FixedColumnWidth(52),
              3: FixedColumnWidth(66),
              4: FixedColumnWidth(40),
              5: FixedColumnWidth(92),
              6: FlexColumnWidth(),
            },
            children: [
              TableRow(children: [head('Date'), head('Time'), head('Slot'), head('BP'), head('Pulse'), head('Category'), head('Note')]),
              for (final r in rows)
                TableRow(
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: _line)),
                  ),
                  children: [
                    cell(DateFormat('EEE d MMM').format(r.at)),
                    cell(DateFormat('h:mm a').format(r.at)),
                    cell(BpSlot.label(r.slot)),
                    cell('${r.sys}/${r.dia}', bold: true),
                    cell(r.pulse > 0 ? '${r.pulse}' : '–'),
                    Row(
                      children: [
                        Icon(bpStatusIcon(r.category), size: 10, color: bpStatusColor(r.category)),
                        const SizedBox(width: 3),
                        Expanded(child: cell(r.category.label)),
                      ],
                    ),
                    cell(r.note, color: _muted),
                  ],
                ),
            ],
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('No readings in this period.', style: _t(10, color: _muted)),
            ),
        ],
      ),
    );
  }
}
