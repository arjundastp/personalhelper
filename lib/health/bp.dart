/// Blood pressure readings: model, categories and statistics. Pure Dart (unit-tested).
library;

import 'dart:math' as math;

/// When in the day a reading was taken.
abstract class BpSlot {
  static const morning = 'morning';
  static const night = 'night';
  static const other = 'other';

  /// Default from the time: before noon = morning, from 5 PM = night, otherwise other.
  static String forTime(DateTime t) => t.hour < 12 ? morning : (t.hour >= 17 ? night : other);

  static String label(String s) => switch (s) {
    morning => 'Morning',
    night => 'Night',
    _ => 'Other',
  };
}

class BpReading {
  final int id;
  final DateTime at;
  final int sys, dia, pulse;
  final String slot;
  final String note;

  const BpReading({required this.id, required this.at, required this.sys, required this.dia, required this.pulse, required this.slot, this.note = ''});

  BpCategory get category => BpCategory.of(sys, dia);

  Map<String, dynamic> toJson() => {'id': id, 'at': at.millisecondsSinceEpoch, 'sys': sys, 'dia': dia, 'pulse': pulse, 'slot': slot, 'note': note};

  factory BpReading.fromJson(Map<String, dynamic> j) {
    final at = DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt());
    return BpReading(
      id: (j['id'] as num).toInt(),
      at: at,
      sys: (j['sys'] as num).toInt(),
      dia: (j['dia'] as num).toInt(),
      pulse: (j['pulse'] as num?)?.toInt() ?? 0,
      slot: j['slot'] as String? ?? BpSlot.forTime(at),
      note: j['note'] as String? ?? '',
    );
  }

  BpReading copyWith({DateTime? at, int? sys, int? dia, int? pulse, String? slot, String? note}) => BpReading(
    id: id,
    at: at ?? this.at,
    sys: sys ?? this.sys,
    dia: dia ?? this.dia,
    pulse: pulse ?? this.pulse,
    slot: slot ?? this.slot,
    note: note ?? this.note,
  );
}

/// Adult blood pressure categories (2017 ACC/AHA guideline), plus "low" below 90/60.
/// Information only; a doctor's own targets may differ.
enum BpCategory {
  low('Low', 'Below 90 / 60'),
  normal('Normal', 'Below 120 / 80'),
  elevated('Elevated', '120–129 / below 80'),
  stage1('High · stage 1', '130–139 or 80–89'),
  stage2('High · stage 2', '140+ or 90+'),
  crisis('Very high', 'Above 180 or above 120');

  final String label;
  final String range;
  const BpCategory(this.label, this.range);

  static BpCategory of(int sys, int dia) {
    if (sys > 180 || dia > 120) return crisis;
    if (sys >= 140 || dia >= 90) return stage2;
    if (sys >= 130 || dia >= 80) return stage1;
    if (sys >= 120) return elevated;
    if (sys < 90 || dia < 60) return low;
    return normal;
  }
}

/// Validation for the entry form. Null = fine.
String? checkReading(int? sys, int? dia, int? pulse) {
  if (sys == null || dia == null) return 'Enter both numbers, e.g. 120 and 80.';
  if (sys < 60 || sys > 260) return 'Systolic (the top number) is usually between 60 and 260.';
  if (dia < 30 || dia > 180) return 'Diastolic (the bottom number) is usually between 30 and 180.';
  if (dia >= sys) return 'The top number (systolic) should be higher than the bottom one.';
  if (pulse != null && (pulse < 30 || pulse > 220)) return 'Pulse is usually between 30 and 220.';
  return null;
}

class BpAverage {
  final int count;
  final double sys, dia, pulse;
  const BpAverage(this.count, this.sys, this.dia, this.pulse);
  static const empty = BpAverage(0, 0, 0, 0);

  String get text => count == 0 ? '–' : '${sys.round()}/${dia.round()}';

  static BpAverage of(Iterable<BpReading> rs) {
    final l = rs.toList();
    if (l.isEmpty) return empty;
    final withPulse = l.where((r) => r.pulse > 0).toList();
    return BpAverage(
      l.length,
      l.map((r) => r.sys).reduce((a, b) => a + b) / l.length,
      l.map((r) => r.dia).reduce((a, b) => a + b) / l.length,
      withPulse.isEmpty ? 0 : withPulse.map((r) => r.pulse).reduce((a, b) => a + b) / withPulse.length,
    );
  }
}

/// Numbers for a period, for the screen and the doctor's report.
class BpStats {
  final DateTime from, to; // inclusive days
  final List<BpReading> readings; // oldest first
  final BpAverage all, morning, night;
  final BpReading? highest, lowest; // by systolic
  final int? pulseMin, pulseMax;
  final Map<BpCategory, int> categories;
  final int daysWithReadings, days;

  BpStats._(
    this.from,
    this.to,
    this.readings,
    this.all,
    this.morning,
    this.night,
    this.highest,
    this.lowest,
    this.pulseMin,
    this.pulseMax,
    this.categories,
    this.daysWithReadings,
    this.days,
  );

  factory BpStats.of(List<BpReading> source, DateTime from, DateTime to) {
    final f = DateTime(from.year, from.month, from.day);
    final t = DateTime(to.year, to.month, to.day, 23, 59, 59, 999);
    final rs = source.where((r) => !r.at.isBefore(f) && !r.at.isAfter(t)).toList()..sort((a, b) => a.at.compareTo(b.at));
    BpReading? hi, lo;
    for (final r in rs) {
      if (hi == null || r.sys > hi.sys || (r.sys == hi.sys && r.dia > hi.dia)) hi = r;
      if (lo == null || r.sys < lo.sys || (r.sys == lo.sys && r.dia < lo.dia)) lo = r;
    }
    final pulses = rs.where((r) => r.pulse > 0).map((r) => r.pulse).toList();
    final cats = {for (final c in BpCategory.values) c: 0};
    for (final r in rs) {
      cats[r.category] = cats[r.category]! + 1;
    }
    final dayKeys = rs.map((r) => DateTime(r.at.year, r.at.month, r.at.day)).toSet();
    return BpStats._(
      f,
      DateTime(to.year, to.month, to.day),
      rs,
      BpAverage.of(rs),
      BpAverage.of(rs.where((r) => r.slot == BpSlot.morning)),
      BpAverage.of(rs.where((r) => r.slot == BpSlot.night)),
      hi,
      lo,
      pulses.isEmpty ? null : pulses.reduce((a, b) => a < b ? a : b),
      pulses.isEmpty ? null : pulses.reduce((a, b) => a > b ? a : b),
      cats,
      dayKeys.length,
      t.difference(f).inDays + 1,
    );
  }

  Map<String, dynamic> toJson() => {
    'from': from.toIso8601String().substring(0, 10),
    'to': to.toIso8601String().substring(0, 10),
    'count': all.count,
    'days': days,
    'daysWithReadings': daysWithReadings,
    'avg': _avg(all),
    'morning': _avg(morning),
    'night': _avg(night),
    'highest': highest == null ? null : {'sys': highest!.sys, 'dia': highest!.dia, 'at': highest!.at.millisecondsSinceEpoch},
    'lowest': lowest == null ? null : {'sys': lowest!.sys, 'dia': lowest!.dia, 'at': lowest!.at.millisecondsSinceEpoch},
    'pulseMin': pulseMin,
    'pulseMax': pulseMax,
    'categories': [
      for (final c in BpCategory.values)
        if (categories[c]! > 0) {'label': c.label, 'range': c.range, 'count': categories[c], 'key': c.name},
    ],
  };

  static Map<String, dynamic> _avg(BpAverage a) => {'count': a.count, 'sys': a.sys.round(), 'dia': a.dia.round(), 'pulse': a.pulse.round()};
}

/// Spreadsheet export (opens in Excel / Google Sheets).
String bpCsv(List<BpReading> rs) {
  String q(String s) => '"${s.replaceAll('"', '""')}"';
  final b = StringBuffer('Date,Time,Slot,Systolic (mmHg),Diastolic (mmHg),Pulse (bpm),Category,Note\n');
  for (final r in [...rs]..sort((a, b) => a.at.compareTo(b.at))) {
    final d = r.at;
    String two(int n) => n.toString().padLeft(2, '0');
    b.write(
      '${d.year}-${two(d.month)}-${two(d.day)},${two(d.hour)}:${two(d.minute)},${BpSlot.label(r.slot)},${r.sys},${r.dia},'
      '${r.pulse > 0 ? r.pulse : ''},${q(r.category.label)},${q(r.note)}\n',
    );
  }
  return b.toString();
}

// ================================================================ comparisons

/// Difference between two averages (a − b), or null when either side has no readings.
({int sys, int dia, int pulse})? bpDiff(BpAverage a, BpAverage b) {
  if (a.count == 0 || b.count == 0) return null;
  return (sys: (a.sys - b.sys).round(), dia: (a.dia - b.dia).round(), pulse: a.pulse == 0 || b.pulse == 0 ? 0 : (a.pulse - b.pulse).round());
}

/// "+11/+8", "−4/−3", "0/+1".
String bpDiffText(({int sys, int dia, int pulse}) d) {
  String f(int v) => v > 0 ? '+$v' : (v < 0 ? '−${-v}' : '0');
  return '${f(d.sys)}/${f(d.dia)}';
}

class BpMonth {
  final int year, month;
  final BpAverage all, morning, night;
  final int normalPct; // share of readings in the Normal range
  const BpMonth(this.year, this.month, this.all, this.morning, this.night, this.normalPct);
}

/// Comparisons for the doctor's report: morning vs night, this period vs the one before,
/// start vs end of the period, month by month, by weekday, and day-to-day variability.
class BpComparison {
  final BpStats stats;
  final BpStats previous; // the same number of days just before
  final BpAverage firstWeek, lastWeek; // first / last 7 days of the period (or halves when shorter than 14 days)
  final String firstLabel, lastLabel;
  final List<BpMonth> months; // oldest first; at least the months of the period, up to 3 when data allows
  final Map<int, BpAverage> weekdays; // 1 = Monday … 7 = Sunday
  final double? sysSd, diaSd; // spread of single readings
  final double? dayToDay; // average change in daily systolic average between consecutive days with readings

  BpComparison._(
    this.stats,
    this.previous,
    this.firstWeek,
    this.lastWeek,
    this.firstLabel,
    this.lastLabel,
    this.months,
    this.weekdays,
    this.sysSd,
    this.diaSd,
    this.dayToDay,
  );

  factory BpComparison.of(List<BpReading> all, BpStats s) {
    final prevTo = s.from.subtract(const Duration(days: 1));
    final previous = BpStats.of(all, prevTo.subtract(Duration(days: s.days - 1)), prevTo);

    final span = s.days >= 14 ? 7 : (s.days / 2).ceil();
    final firstEnd = s.from.add(Duration(days: span - 1));
    final lastStart = s.to.subtract(Duration(days: span - 1));
    bool inDays(BpReading r, DateTime a, DateTime b) {
      final d = DateTime(r.at.year, r.at.month, r.at.day);
      return !d.isBefore(a) && !d.isAfter(b);
    }

    final firstWeek = BpAverage.of(s.readings.where((r) => inDays(r, s.from, firstEnd)));
    final lastWeek = BpAverage.of(s.readings.where((r) => inDays(r, lastStart, s.to)));

    // Months touched by the period, plus earlier months (up to 3 in total) when there is data for them.
    final months = <BpMonth>[];
    var y = s.to.year, m = s.to.month;
    while (months.length < 6) {
      final inMonth = all.where((r) => r.at.year == y && r.at.month == m).toList();
      final first = DateTime(y, m);
      final touched = !DateTime(y, m + 1).isBefore(s.from) && !first.isAfter(s.to);
      if (!touched && (inMonth.isEmpty || months.length >= 3)) break;
      if (inMonth.isNotEmpty) {
        final normal = inMonth.where((r) => r.category == BpCategory.normal).length;
        months.insert(
          0,
          BpMonth(
            y,
            m,
            BpAverage.of(inMonth),
            BpAverage.of(inMonth.where((r) => r.slot == BpSlot.morning)),
            BpAverage.of(inMonth.where((r) => r.slot == BpSlot.night)),
            (normal * 100 / inMonth.length).round(),
          ),
        );
      }
      m--;
      if (m == 0) {
        m = 12;
        y--;
      }
    }

    final weekdays = {for (var d = 1; d <= 7; d++) d: BpAverage.of(s.readings.where((r) => r.at.weekday == d))};

    double? sd(List<int> v) {
      if (v.length < 2) return null;
      final mean = v.reduce((a, b) => a + b) / v.length;
      var sum = 0.0;
      for (final x in v) {
        sum += (x - mean) * (x - mean);
      }
      return math.sqrt(sum / (v.length - 1));
    }

    final byDay = <DateTime, List<int>>{};
    for (final r in s.readings) {
      byDay.putIfAbsent(DateTime(r.at.year, r.at.month, r.at.day), () => []).add(r.sys);
    }
    final dailyAvg = (byDay.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).map((e) => e.value.reduce((a, b) => a + b) / e.value.length).toList();
    double? d2d;
    if (dailyAvg.length >= 2) {
      var total = 0.0;
      for (var i = 1; i < dailyAvg.length; i++) {
        total += (dailyAvg[i] - dailyAvg[i - 1]).abs();
      }
      d2d = total / (dailyAvg.length - 1);
    }

    String label(DateTime a, DateTime b) => '${_d(a)}–${_d(b)}';
    return BpComparison._(
      s,
      previous,
      firstWeek,
      lastWeek,
      label(s.from, firstEnd),
      label(lastStart, s.to),
      months,
      weekdays,
      sd(s.readings.map((r) => r.sys).toList()),
      sd(s.readings.map((r) => r.dia).toList()),
      d2d,
    );
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _d(DateTime d) => '${d.day} ${_months[d.month - 1]}';
  static String monthName(BpMonth m) => '${_months[m.month - 1]} ${m.year}';

  /// Weekdays with the highest and lowest average systolic (only days with readings).
  ({int high, int low})? get weekdayExtremes {
    final days = weekdays.entries.where((e) => e.value.count > 0).toList();
    if (days.length < 2) return null;
    days.sort((a, b) => a.value.sys.compareTo(b.value.sys));
    return (high: days.last.key, low: days.first.key);
  }
}
