/// Working-hours tracking from the ERP timesheet that the Claude routine adds to the daily summary.
///
/// Rules (company policy):
/// - Working days: Monday–Saturday, except the 2nd and 4th Saturday; Sundays are off.
///   Company holidays (from the ERP) are not working days and add no hours.
/// - Salary date: the last working day of the month.
/// - A month's hours run from the previous month's salary date up to the day before this
///   month's salary date (work done ON the salary date counts for the next month).
/// - Paid leave (any type except leave without pay) adds 6.8 h; a half day adds 3.4 h.
/// - 150 h is the minimum, 160 h the target.
library;

import '../models.dart' show isoDate, dateOnly;

const double leaveHours = 6.8;
const double minHours = 150;
const double targetHours = 160;

class TimesheetLeave {
  final String date; // yyyy-MM-dd
  final String type;
  final bool half;
  final bool paid;
  final String status; // approved | pending | ...
  const TimesheetLeave({required this.date, required this.type, this.half = false, this.paid = true, this.status = 'approved'});

  double get credit => paid ? (half ? leaveHours / 2 : leaveHours) : 0;

  factory TimesheetLeave.fromJson(Map<String, dynamic> j) {
    final type = (j['type'] ?? 'Leave').toString();
    final lower = type.toLowerCase();
    final unpaid = lower.contains('without pay') || RegExp(r'\b(lwp|lop)\b').hasMatch(lower);
    return TimesheetLeave(
      date: (j['date'] ?? '').toString(),
      type: type,
      half: j['half'] == true,
      paid: j['paid'] is bool ? j['paid'] as bool : !unpaid,
      status: (j['status'] ?? 'approved').toString().toLowerCase(),
    );
  }
}

/// What the routine sends under "timesheet" in the summary JSON.
class Timesheet {
  final String asOf; // last day the data covers
  final String source;
  final Map<String, double> hours; // date -> hours logged
  final List<TimesheetLeave> leaves;
  final Map<String, String> holidays; // date -> name

  const Timesheet({required this.asOf, this.source = 'ERP', this.hours = const {}, this.leaves = const [], this.holidays = const {}});

  static Timesheet? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = Map<String, dynamic>.from(raw);
    final hours = <String, double>{};
    for (final d in (j['days'] as List?) ?? const []) {
      if (d is! Map) continue;
      final date = d['date']?.toString() ?? '';
      final h = (d['hours'] as num?)?.toDouble();
      if (date.length == 10 && h != null) hours[date] = (hours[date] ?? 0) + h;
    }
    final holidays = <String, String>{};
    for (final h in (j['holidays'] as List?) ?? const []) {
      if (h is Map && h['date'] != null) holidays[h['date'].toString()] = (h['name'] ?? 'Holiday').toString();
      if (h is String) holidays[h] = 'Holiday';
    }
    return Timesheet(
      asOf: (j['asOf'] ?? '').toString(),
      source: (j['source'] ?? 'ERP').toString(),
      hours: hours,
      leaves: [
        for (final l in (j['leaves'] as List?) ?? const [])
          if (l is Map) TimesheetLeave.fromJson(Map<String, dynamic>.from(l)),
      ].where((l) => l.date.length == 10 && l.status != 'rejected' && l.status != 'cancelled').toList(),
      holidays: holidays,
    );
  }
}

/// Is [d] a working day? (2nd/4th Saturday, Sunday and company holidays are off.)
bool isWorkingDay(DateTime d, {Set<String> holidays = const {}}) {
  if (holidays.contains(isoDate(d))) return false;
  if (d.weekday == DateTime.sunday) return false;
  if (d.weekday == DateTime.saturday) {
    final nth = (d.day - 1) ~/ 7 + 1;
    if (nth == 2 || nth == 4) return false;
  }
  return true;
}

/// Last working day of the month.
DateTime salaryDate(int year, int month, {Set<String> holidays = const {}}) {
  var d = DateTime(year, month + 1, 0); // last day of the month
  while (!isWorkingDay(d, holidays: holidays)) {
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return d;
}

/// The hours period [today] belongs to: from the previous salary date up to the day before the
/// next salary date. [month] is the month whose salary it decides.
({DateTime start, DateTime end, DateTime salary, int year, int month}) periodFor(DateTime today, {Set<String> holidays = const {}}) {
  final t = dateOnly(today);
  final thisSalary = salaryDate(t.year, t.month, holidays: holidays);
  if (!t.isBefore(thisSalary)) {
    // On or after this month's salary date: the hours count for next month.
    final next = salaryDate(t.year, t.month + 1, holidays: holidays);
    return (start: thisSalary, end: next.subtract(const Duration(days: 1)), salary: next, year: next.year, month: next.month);
  }
  final prev = salaryDate(t.year, t.month - 1, holidays: holidays);
  return (start: prev, end: thisSalary.subtract(const Duration(days: 1)), salary: thisSalary, year: thisSalary.year, month: thisSalary.month);
}

class HoursStatus {
  final DateTime start, end, salary;
  final int month, year;
  final double logged; // timesheet hours in the period
  final double leaveCredit; // paid leave up to today
  final double plannedLeaveCredit; // paid leave after today, still in the period
  final double leaveDays; // full-day equivalents, up to today (a half day = 0.5)
  final int workdaysTotal;
  final int workdaysLeft; // after today, minus leave days already planned
  final bool todayCounted; // today's hours are already in the data
  final bool todayOpen; // today is a working day, not on leave, with no hours in the data yet
  final String asOf;
  final List<({String date, double hours})> days; // per working day so far, oldest first
  final List<TimesheetLeave> leaves; // in the period

  HoursStatus({
    required this.start,
    required this.end,
    required this.salary,
    required this.month,
    required this.year,
    required this.logged,
    required this.leaveCredit,
    required this.plannedLeaveCredit,
    required this.leaveDays,
    required this.workdaysTotal,
    required this.workdaysLeft,
    required this.todayCounted,
    required this.todayOpen,
    required this.asOf,
    required this.days,
    required this.leaves,
  });

  double get total => logged + leaveCredit;

  /// Including paid leave already planned later in the period.
  double get projectedFloor => total + plannedLeaveCredit;

  double needFor(double goal) => (goal - projectedFloor).clamp(0, double.infinity);

  /// Hours per remaining working day to reach [goal]; null when no working days are left.
  double? perDayFor(double goal) {
    final need = needFor(goal);
    if (need <= 0) return 0;
    final days = workdaysLeft + (todayOpen ? 1 : 0);
    return days == 0 ? null : need / days;
  }

  bool get minMet => projectedFloor >= minHours;
  bool get targetMet => projectedFloor >= targetHours;

  /// on track = the minimum can still be reached at up to 8 h per remaining day.
  bool get atRisk {
    final p = perDayFor(minHours);
    return p == null ? !minMet : p > 8;
  }
}

/// Works out this period's numbers from the routine's timesheet.
HoursStatus computeHours(Timesheet ts, DateTime now) {
  final holidays = ts.holidays.keys.toSet();
  final today = dateOnly(now);
  final p = periodFor(today, holidays: holidays);
  final startKey = isoDate(p.start), endKey = isoDate(p.end), todayKey = isoDate(today);
  bool inPeriod(String d) => d.compareTo(startKey) >= 0 && d.compareTo(endKey) <= 0;

  var logged = 0.0;
  final days = <({String date, double hours})>[];
  for (var d = p.start; !d.isAfter(p.end) && !d.isAfter(today); d = DateTime(d.year, d.month, d.day + 1)) {
    final k = isoDate(d);
    final h = ts.hours[k] ?? 0;
    logged += h;
    if (h > 0 || isWorkingDay(d, holidays: holidays)) days.add((date: k, hours: h));
  }

  final leaves = ts.leaves.where((l) => inPeriod(l.date)).toList()..sort((a, b) => a.date.compareTo(b.date));
  var credit = 0.0, planned = 0.0, leaveDays = 0.0;
  final leaveDates = <String>{};
  for (final l in leaves) {
    if (l.date.compareTo(todayKey) <= 0) {
      credit += l.credit;
      leaveDays += l.half ? 0.5 : 1;
    } else {
      planned += l.credit;
      if (!l.half) leaveDates.add(l.date);
    }
  }

  var total = 0, left = 0;
  for (var d = p.start; !d.isAfter(p.end); d = DateTime(d.year, d.month, d.day + 1)) {
    if (!isWorkingDay(d, holidays: holidays)) continue;
    total++;
    if (d.isAfter(today) && !leaveDates.contains(isoDate(d))) left++;
  }

  final todayCounted = (ts.hours[todayKey] ?? 0) > 0 || ts.asOf.compareTo(todayKey) >= 0;
  final onLeaveToday = leaves.any((l) => l.date == todayKey && !l.half);
  final todayInPeriod = inPeriod(todayKey);
  return HoursStatus(
    start: p.start,
    end: p.end,
    salary: p.salary,
    month: p.month,
    year: p.year,
    logged: logged,
    leaveCredit: credit,
    plannedLeaveCredit: planned,
    leaveDays: leaveDays,
    workdaysTotal: total,
    workdaysLeft: left,
    todayCounted: todayCounted,
    todayOpen: todayInPeriod && !todayCounted && !onLeaveToday && isWorkingDay(today, holidays: holidays),
    asOf: ts.asOf,
    days: days,
    leaves: leaves,
  );
}
