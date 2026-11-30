import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../sprint/insights_view.dart' show SprintColors;
import 'team_state.dart';
import 'timesheet.dart';

/// The clock used for the card (tests set a fixed day).
DateTime Function() hoursClock = DateTime.now;

String _h(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Home: "December hours". This month's ERP timesheet hours against the 150 h minimum and 160 h target.
class HoursCard extends StatelessWidget {
  const HoursCard({super.key});

  @override
  Widget build(BuildContext context) {
    final team = TeamState.instance;
    if (!team.enabled || !team.hoursOnHome) return const SizedBox.shrink();
    final c = SprintColors.of(context);
    final ts = team.latestTimesheet;
    if (ts == null) {
      return _Frame(
        child: Row(
          children: [
            Icon(Icons.schedule_rounded, color: c.muted, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Working hours will show here once your Claude routine adds the ERP timesheet.',
                style: TextStyle(fontSize: 13, color: c.muted, height: 1.35),
              ),
            ),
          ],
        ),
      );
    }
    final s = computeHours(ts, hoursClock());
    final month = DateFormat('MMMM').format(DateTime(s.year, s.month));
    final pace = s.perDayFor(minHours);
    // Green while on pace (a normal 6.8 h day is enough), orange when tight, red when 8 h/day won't do.
    final color = s.minMet || (pace != null && pace <= leaveHours) ? c.done : (s.atRisk ? const Color(0xFFD93025) : const Color(0xFFE5773A));
    final need = s.needFor(minHours);
    final perDay = s.perDayFor(minHours);
    final daysLeft = s.workdaysLeft + (s.todayOpen ? 1 : 0);
    final line = s.targetMet
        ? '160 h target reached. Well done!'
        : s.minMet
        ? 'Minimum reached · ${_h(s.needFor(targetHours))} h more for 160'
        : perDay == null
        ? '${_h(need)} h short of 150, and no working days left'
        : 'Need ${_h(need)} h · $daysLeft work day${daysLeft == 1 ? '' : 's'} left · ${perDay.toStringAsFixed(1)} h/day';
    return _Frame(
      onTap: () => showHoursDetails(context, s, ts),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_rounded, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$month hours',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
                ),
              ),
              Text('Salary ${DateFormat('d MMM').format(s.salary)}', style: TextStyle(fontSize: 12.5, color: c.muted)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _h(s.total),
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: c.ink, height: 1),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 2),
                child: Text('/ 150 h', style: TextStyle(fontSize: 14, color: c.muted)),
              ),
              const Spacer(),
              if (s.plannedLeaveCredit > 0) Text('+${_h(s.plannedLeaveCredit)} h leave ahead', style: TextStyle(fontSize: 12, color: c.muted)),
            ],
          ),
          const SizedBox(height: 8),
          _Bar(value: s.total, planned: s.plannedLeaveCredit, color: color),
          const SizedBox(height: 6),
          Text(
            line,
            style: TextStyle(fontSize: 13, color: color == c.done ? c.ink : color, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            'Logged ${_h(s.logged)} h + leave ${_h(s.leaveCredit)} h · from ${ts.source}, up to ${DateFormat('d MMM').format(DateTime.parse(s.asOf.isEmpty ? DateTime.now().toIso8601String() : s.asOf))}',
            style: TextStyle(fontSize: 11.5, color: c.muted),
          ),
        ],
      ),
    );
  }
}

class _Frame extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Frame({required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      ),
    );
  }
}

/// 0–160 h bar with a marker at 150 h; planned leave shown lighter.
class _Bar extends StatelessWidget {
  final double value, planned;
  final Color color;
  const _Bar({required this.value, required this.planned, required this.color});

  @override
  Widget build(BuildContext context) {
    final c = SprintColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        double x(double h) => (h / targetHours).clamp(0.0, 1.0) * w;
        return SizedBox(
          height: 22,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 4,
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(color: c.track, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              if (planned > 0)
                Positioned(
                  left: 0,
                  top: 4,
                  child: Container(
                    width: x(value + planned),
                    height: 8,
                    decoration: BoxDecoration(color: color.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              Positioned(
                left: 0,
                top: 4,
                child: Container(
                  width: x(value),
                  height: 8,
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              Positioned(
                left: x(minHours) - 1,
                top: 0,
                child: Container(width: 2, height: 16, color: c.ink.withValues(alpha: 0.55)),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bottom sheet: the period, the breakdown, what each goal needs, leaves and daily hours.
void showHoursDetails(BuildContext context, HoursStatus s, Timesheet ts) {
  final c = SprintColors.of(context);
  final df = DateFormat('EEE d MMM');
  Widget row(String a, String b, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            a,
            style: TextStyle(fontSize: 14, color: c.ink, fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
          ),
        ),
        Text(
          b,
          style: TextStyle(fontSize: 14, color: c.ink, fontWeight: bold ? FontWeight.w700 : FontWeight.w500),
        ),
      ],
    ),
  );
  Widget goal(double g, String label) {
    final need = s.needFor(g);
    final per = s.perDayFor(g);
    return row('$label (${_h(g)} h)', need <= 0 ? 'Reached' : (per == null ? '${_h(need)} h short' : '${_h(need)} h · ${per.toStringAsFixed(1)} h/day'));
  }

  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(
            '${DateFormat('MMMM y').format(DateTime(s.year, s.month))} hours',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: c.ink),
          ),
          const SizedBox(height: 2),
          Text('${df.format(s.start)} – ${df.format(s.end)} · salary on ${df.format(s.salary)}', style: TextStyle(fontSize: 13, color: c.muted)),
          const SizedBox(height: 14),
          row('Logged in ${ts.source}', '${_h(s.logged)} h'),
          row('Paid leave (${_h(s.leaveDays)} day${s.leaveDays == 1 ? '' : 's'})', '${_h(s.leaveCredit)} h'),
          if (s.plannedLeaveCredit > 0) row('Paid leave still ahead', '${_h(s.plannedLeaveCredit)} h'),
          Divider(color: c.track),
          row('Total so far', '${_h(s.total)} h', bold: true),
          const SizedBox(height: 10),
          goal(minHours, 'Minimum'),
          goal(targetHours, 'Target'),
          row('Working days', '${s.workdaysTotal} in the month · ${s.workdaysLeft + (s.todayOpen ? 1 : 0)} left'),
          if (s.leaves.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Leaves',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
            ),
            for (final l in s.leaves)
              row(
                '${df.format(DateTime.parse(l.date))} · ${l.type}${l.half ? ' (half)' : ''}${l.status == 'approved' ? '' : ' · ${l.status}'}',
                l.paid ? '+${_h(l.credit)} h' : 'unpaid',
              ),
          ],
          const SizedBox(height: 14),
          Text(
            'Day by day',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink),
          ),
          for (final d in s.days.reversed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 92,
                    child: Text(df.format(DateTime.parse(d.date)), style: TextStyle(fontSize: 13, color: c.muted)),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: (d.hours / 9).clamp(0.0, 1.0),
                        minHeight: 6,
                        color: d.hours >= leaveHours ? c.done : c.notDone,
                        backgroundColor: c.track,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 46,
                    child: Text(
                      d.hours == 0 ? (s.leaves.any((l) => l.date == d.date) ? 'leave' : '–') : _h(d.hours),
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 13, color: c.ink),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            'Rules: paid leave 6.8 h (half day 3.4 h), leave without pay 0. 2nd and 4th Saturdays, Sundays and company holidays are off. '
            'Work on the salary date counts for next month.',
            style: TextStyle(fontSize: 11.5, color: c.muted, height: 1.4),
          ),
        ],
      ),
    ),
  );
}
