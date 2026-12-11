import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../format.dart' show fmtDay, fmtMinutesOfDay;
import '../main.dart' show AppColors;
import '../screens/settings_screen.dart' show GeneralSettingsLink;
import '../sprint/insights_view.dart' show SprintColors;
import '../widgets.dart';
import 'bp.dart';
import 'bp_chart.dart';
import 'health_state.dart';
import 'report_screen.dart';

/// Health tab: blood pressure and pulse, morning and night, with trends and a report for your doctor.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key});

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  final h = HealthState.instance;
  int days = 30;

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    return ListenableBuilder(
      listenable: h,
      builder: (context, _) {
        final s = h.stats(days);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Health'),
            actions: [
              IconButton(
                tooltip: 'Report for your doctor',
                onPressed: h.readings.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BpReportScreen())),
                icon: const Icon(Icons.picture_as_pdf_outlined),
              ),
              IconButton(
                tooltip: 'Health settings',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HealthSettingsScreen())),
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'logBp',
            onPressed: () => showBpEntry(context),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Log reading'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
            children: [
              _Today(h: h),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    'Trends',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink),
                  ),
                  const Spacer(),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: Theme.of(context).textTheme.labelMedium?.copyWith(fontSize: 12.5),
                    ),
                    segments: const [
                      ButtonSegment(value: 7, label: Text('7 d')),
                      ButtonSegment(value: 30, label: Text('30 d')),
                      ButtonSegment(value: 90, label: Text('90 d')),
                      ButtonSegment(value: 0, label: Text('All')),
                    ],
                    selected: {days},
                    onSelectionChanged: (v) => setState(() => days = v.first),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _Tile(label: 'Morning avg', value: s.morning.text, note: s.morning.count == 0 ? 'no readings' : '${s.morning.count} readings'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Tile(label: 'Night avg', value: s.night.text, note: s.night.count == 0 ? 'no readings' : '${s.night.count} readings'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Tile(label: 'Pulse avg', value: s.all.pulse == 0 ? '–' : '${s.all.pulse.round()}', note: 'bpm'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Blood pressure (mmHg)',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    const SizedBox(height: 6),
                    BpLegend(colors: BpColors.of(context)),
                    const SizedBox(height: 8),
                    BpChart(readings: s.readings, from: s.from, to: s.to, series: BpSeries.pressure, height: 200),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pulse (bpm)',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    const SizedBox(height: 8),
                    BpChart(readings: s.readings, from: s.from, to: s.to, series: BpSeries.pulse, height: 120),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _Card(child: _Categories(stats: s)),
              const SizedBox(height: 16),
              Text(
                'Readings',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink),
              ),
              const SizedBox(height: 6),
              if (s.readings.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text('No readings in this period. Tap "Log reading" to add one.', style: TextStyle(fontSize: 14, color: c.muted)),
                ),
              for (final r in s.readings.reversed) _ReadingRow(reading: r),
            ],
          ),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
    decoration: BoxDecoration(color: SprintColors.of(context).card, borderRadius: BorderRadius.circular(14)),
    child: child,
  );
}

class _Tile extends StatelessWidget {
  final String label, value, note;
  const _Tile({required this.label, required this.value, required this.note});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.muted)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: c.ink),
            ),
          ),
          Text(note, style: TextStyle(fontSize: 11.5, color: c.muted)),
        ],
      ),
    );
  }
}

/// Today: latest reading, and whether the morning / night readings are done.
class _Today extends StatelessWidget {
  final HealthState h;
  const _Today({required this.h});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    final last = h.latest;
    Widget slot(String s, int minute, bool on) {
      final r = h.todayIn(s);
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: r == null ? () => showBpEntry(context, slot: s) : () => showBpEntry(context, edit: r),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: r == null ? Theme.of(context).colorScheme.outlineVariant : c.done, width: 1.3),
            ),
            child: Row(
              children: [
                Icon(r == null ? Icons.radio_button_unchecked_rounded : Icons.check_circle_rounded, size: 20, color: r == null ? c.muted : c.done),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        BpSlot.label(s),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                      ),
                      Text(
                        r == null ? (on ? 'Due ${fmtMinutesOfDay(context, minute)}' : 'Tap to log') : '${r.sys}/${r.dia}${r.pulse > 0 ? ' · ${r.pulse}' : ''}',
                        style: TextStyle(fontSize: 12.5, color: r == null ? c.muted : c.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Today',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink),
                ),
              ),
              if (last != null) Text('Last: ${fmtDay(last.at)}, ${DateFormat('h:mm a').format(last.at)}', style: TextStyle(fontSize: 12, color: c.muted)),
            ],
          ),
          if (last != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${last.sys}/${last.dia}',
                  style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: c.ink, height: 1),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 3),
                  child: Text('mmHg', style: TextStyle(fontSize: 13, color: c.muted)),
                ),
                const SizedBox(width: 14),
                if (last.pulse > 0) ...[
                  Icon(Icons.favorite_rounded, size: 16, color: c.muted),
                  const SizedBox(width: 3),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('${last.pulse} bpm', style: TextStyle(fontSize: 15, color: c.ink)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            BpCategoryChip(category: last.category),
          ],
          const SizedBox(height: 12),
          Row(children: [slot(BpSlot.morning, h.morningMin, h.morningOn), const SizedBox(width: 10), slot(BpSlot.night, h.nightMin, h.nightOn)]),
        ],
      ),
    );
  }
}

/// Category with its status colour, icon and label (never colour alone).
class BpCategoryChip extends StatelessWidget {
  final BpCategory category;
  const BpCategoryChip({super.key, required this.category});

  @override
  Widget build(BuildContext context) {
    final col = bpStatusColor(category);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: col.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(bpStatusIcon(category), size: 15, color: col),
          const SizedBox(width: 4),
          Text(
            category.label,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: SprintColors.of(context).ink),
          ),
        ],
      ),
    );
  }
}

class _Categories extends StatelessWidget {
  final BpStats stats;
  const _Categories({required this.stats});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    final total = stats.all.count;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Readings by category',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
        ),
        const SizedBox(height: 6),
        if (total == 0) Text('No readings yet.', style: TextStyle(fontSize: 13, color: c.muted)),
        for (final cat in BpCategory.values)
          if (stats.categories[cat]! > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(bpStatusIcon(cat), size: 16, color: bpStatusColor(cat)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: cat.label,
                            style: TextStyle(fontSize: 13.5, color: c.ink),
                          ),
                          TextSpan(
                            text: '  ${cat.range}',
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Text(
                    '${stats.categories[cat]}  ·  ${(stats.categories[cat]! * 100 / total).round()}%',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 4),
        Text(
          'Categories follow the 2017 ACC/AHA adult guideline, for information only. Your doctor\'s targets may differ.',
          style: TextStyle(fontSize: 11.5, color: c.muted, height: 1.35),
        ),
      ],
    );
  }
}

class _ReadingRow extends StatelessWidget {
  final BpReading reading;
  const _ReadingRow({required this.reading});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    final r = reading;
    return InkWell(
      onTap: () => showBpEntry(context, edit: r),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
        ),
        child: Row(
          children: [
            Icon(bpStatusIcon(r.category), size: 18, color: bpStatusColor(r.category)),
            const SizedBox(width: 10),
            SizedBox(
              width: 96,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(DateFormat('EEE d MMM').format(r.at), style: TextStyle(fontSize: 13, color: c.ink)),
                  Text('${BpSlot.label(r.slot)} · ${DateFormat('h:mm a').format(r.at)}', style: TextStyle(fontSize: 11.5, color: c.muted)),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${r.sys}/${r.dia}${r.pulse > 0 ? '  ·  ${r.pulse} bpm' : ''}',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
                  ),
                  Text(
                    r.note.isEmpty ? r.category.label : '${r.category.label} · ${r.note}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.muted, size: 20),
          ],
        ),
      ),
    );
  }
}

/// "Log reading" sheet: big number fields, morning/night, time and an optional note. Also edits a reading.
Future<void> showBpEntry(BuildContext context, {String? slot, BpReading? edit}) {
  final h = HealthState.instance;
  final sys = TextEditingController(text: edit?.sys.toString() ?? '');
  final dia = TextEditingController(text: edit?.dia.toString() ?? '');
  final pulse = TextEditingController(text: (edit?.pulse ?? 0) > 0 ? edit!.pulse.toString() : '');
  final note = TextEditingController(text: edit?.note ?? '');
  var at = edit?.at ?? h.now();
  var chosen = edit?.slot ?? slot ?? BpSlot.forTime(at);
  String? error;
  final diaFocus = FocusNode(), pulseFocus = FocusNode();

  Widget field(TextEditingController ctrl, String label, String unit, {FocusNode? focus, FocusNode? next, bool autofocus = false}) => Expanded(
    child: TextField(
      controller: ctrl,
      focusNode: focus,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
      textAlign: TextAlign.center,
      textInputAction: next == null ? TextInputAction.done : TextInputAction.next,
      onChanged: (v) {
        if (v.length == 3 || (v.length == 2 && int.parse(v) >= 40 && ctrl != sys)) next?.requestFocus();
      },
      onSubmitted: (_) => next?.requestFocus(),
      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: label,
        helperText: unit,
        border: const OutlineInputBorder(),
        floatingLabelAlignment: FloatingLabelAlignment.center,
      ),
    ),
  );

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 14 + MediaQuery.of(c).viewInsets.bottom),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(edit == null ? 'Log blood pressure' : 'Edit reading', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              Row(
                children: [
                  field(sys, 'Systolic', 'top number', next: diaFocus, autofocus: edit == null),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 0, 8, 22),
                    child: Text('/', style: TextStyle(fontSize: 28)),
                  ),
                  field(dia, 'Diastolic', 'bottom number', focus: diaFocus, next: pulseFocus),
                  const SizedBox(width: 12),
                  field(pulse, 'Pulse', 'optional', focus: pulseFocus),
                ],
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: BpSlot.morning, label: Text('Morning'), icon: Icon(Icons.wb_sunny_outlined, size: 18)),
                  ButtonSegment(value: BpSlot.night, label: Text('Night'), icon: Icon(Icons.nights_stay_outlined, size: 18)),
                  ButtonSegment(value: BpSlot.other, label: Text('Other')),
                ],
                selected: {chosen},
                onSelectionChanged: (v) => set(() => chosen = v.first),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.schedule_rounded, size: 18),
                    label: Text('${fmtDay(at)}, ${DateFormat('h:mm a').format(at)}'),
                    onPressed: () async {
                      final d = await showDatePicker(context: c, initialDate: at, firstDate: DateTime(2020), lastDate: h.now());
                      if (d == null || !c.mounted) return;
                      final t = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(at));
                      if (t == null) return;
                      set(() => at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
                    },
                  ),
                  const Spacer(),
                  if (edit != null)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: AppColors.red),
                      onPressed: () async {
                        await h.delete(edit.id);
                        if (c.mounted) Navigator.pop(c);
                      },
                      child: const Text('Delete'),
                    ),
                ],
              ),
              TextField(
                controller: note,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. after medicine, left arm, felt dizzy', isDense: true),
              ),
              if (error != null) ...[const SizedBox(height: 8), Text(error!, style: const TextStyle(color: AppColors.red, fontSize: 13))],
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
                onPressed: () async {
                  final s = int.tryParse(sys.text), d = int.tryParse(dia.text), p = int.tryParse(pulse.text);
                  final problem = checkReading(s, d, p);
                  if (problem != null) {
                    set(() => error = problem);
                    return;
                  }
                  if (edit == null) {
                    await h.add(sys: s!, dia: d!, pulse: p ?? 0, at: at, slot: chosen, note: note.text);
                  } else {
                    await h.replace(edit.copyWith(sys: s, dia: d, pulse: p ?? 0, at: at, slot: chosen, note: note.text.trim()));
                  }
                  if (c.mounted) Navigator.pop(c);
                },
                child: Text(edit == null ? 'Save reading' : 'Save changes'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Health settings: morning and night reminders.
class HealthSettingsScreen extends StatelessWidget {
  const HealthSettingsScreen({super.key});

  Future<void> _pick(BuildContext context, bool morning) async {
    final h = HealthState.instance;
    final m = morning ? h.morningMin : h.nightMin;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (t == null) return;
    await h.update((s) {
      if (morning) {
        s.morningMin = t.hour * 60 + t.minute;
        s.morningOn = true;
      } else {
        s.nightMin = t.hour * 60 + t.minute;
        s.nightOn = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final h = HealthState.instance;
    return ListenableBuilder(
      listenable: h,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Health settings')),
        body: ListView(
          children: [
            const ListHeader('Reminders to check your blood pressure'),
            OptionRow(
              icon: Icons.wb_sunny_outlined,
              title: 'Morning',
              value: h.morningOn ? '${fmtMinutesOfDay(context, h.morningMin)} · skipped if already logged · tap to change' : 'Off',
              onTap: () => _pick(context, true),
              trailing: Switch(value: h.morningOn, onChanged: (v) => h.update((s) => s.morningOn = v)),
            ),
            OptionRow(
              icon: Icons.nights_stay_outlined,
              title: 'Night',
              value: h.nightOn ? '${fmtMinutesOfDay(context, h.nightMin)} · skipped if already logged · tap to change' : 'Off',
              onTap: () => _pick(context, false),
              trailing: Switch(value: h.nightOn, onChanged: (v) => h.update((s) => s.nightOn = v)),
            ),
            const GroupGap(title: 'Tips for accurate readings'),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                '• Sit quietly for 5 minutes first, back supported, feet flat.\n'
                '• Arm at heart level; the same arm each time.\n'
                '• No coffee, exercise or smoking 30 minutes before.\n'
                '• Morning: before medicine and breakfast. Night: before bed.\n'
                '• Your doctor may ask for 2 readings a minute apart. Log both.',
                style: TextStyle(fontSize: 14, height: 1.55),
              ),
            ),
            const GroupGap(),
            const GeneralSettingsLink(),
          ],
        ),
      ),
    );
  }
}
