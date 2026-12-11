import 'package:flutter_test/flutter_test.dart';
import 'package:remindly/health/bp.dart';

void main() {
  BpReading r(int id, String at, int sys, int dia, int pulse, [String? slot]) {
    final t = DateTime.parse(at);
    return BpReading(id: id, at: t, sys: sys, dia: dia, pulse: pulse, slot: slot ?? BpSlot.forTime(t));
  }

  test('categories follow the ACC/AHA ranges (the higher of the two numbers decides)', () {
    expect(BpCategory.of(115, 75), BpCategory.normal);
    expect(BpCategory.of(125, 78), BpCategory.elevated);
    expect(BpCategory.of(125, 82), BpCategory.stage1); // diastolic pushes it up
    expect(BpCategory.of(135, 70), BpCategory.stage1);
    expect(BpCategory.of(142, 85), BpCategory.stage2);
    expect(BpCategory.of(130, 92), BpCategory.stage2);
    expect(BpCategory.of(185, 100), BpCategory.crisis);
    expect(BpCategory.of(160, 125), BpCategory.crisis);
    expect(BpCategory.of(88, 58), BpCategory.low);
  });

  test('slot from the time of day', () {
    expect(BpSlot.forTime(DateTime(2026, 12, 11, 7, 30)), BpSlot.morning);
    expect(BpSlot.forTime(DateTime(2026, 12, 11, 21)), BpSlot.night);
    expect(BpSlot.forTime(DateTime(2026, 12, 11, 14)), BpSlot.other);
  });

  test('entry checks', () {
    expect(checkReading(120, 80, 70), isNull);
    expect(checkReading(120, null, 70), isNotNull);
    expect(checkReading(80, 120, 70), contains('higher'));
    expect(checkReading(300, 80, 70), contains('Systolic'));
    expect(checkReading(120, 80, 10), contains('Pulse'));
    expect(checkReading(120, 80, null), isNull, reason: 'pulse is optional');
  });

  test('statistics for a period: averages by slot, extremes, categories, days', () {
    final all = [
      r(1, '2026-12-01 07:30', 130, 85, 72),
      r(2, '2026-12-01 21:00', 120, 78, 68),
      r(3, '2026-12-02 07:45', 140, 90, 75),
      r(4, '2026-12-02 21:15', 118, 76, 0), // pulse not entered
      r(5, '2026-11-20 07:00', 170, 100, 90), // outside the period
    ];
    final s = BpStats.of(all, DateTime(2026, 12, 1), DateTime(2026, 12, 7));
    expect(s.readings.map((x) => x.id), [1, 2, 3, 4]);
    expect(s.all.count, 4);
    expect(s.morning.text, '135/88');
    expect(s.night.text, '119/77');
    expect(s.all.pulse, closeTo((72 + 68 + 75) / 3, 1e-9), reason: 'missing pulse is not averaged as 0');
    expect(s.highest!.id, 3);
    expect(s.lowest!.id, 4);
    expect((s.pulseMin, s.pulseMax), (68, 75));
    expect(s.categories[BpCategory.stage1], 1);
    expect(s.categories[BpCategory.stage2], 1);
    expect(s.daysWithReadings, 2);
    expect(s.days, 7);
  });

  test('json round trip and csv', () {
    final x = r(7, '2026-12-03 07:05', 128, 84, 71).copyWith(note: 'after "coffee"');
    final back = BpReading.fromJson(x.toJson());
    expect((back.sys, back.dia, back.pulse, back.slot, back.note), (128, 84, 71, BpSlot.morning, 'after "coffee"'));
    final csv = bpCsv([x]);
    expect(csv.split('\n')[1], '2026-12-03,07:05,Morning,128,84,71,"High · stage 1","after ""coffee"""');
  });

  test('comparisons: morning vs night, previous period, first vs last week, months, weekdays, variability', () {
    final all = <BpReading>[];
    var id = 1;
    // Oct 2026: higher (140/90 mornings, 130/85 nights); Nov 1–30: improving from 136 to 122 mornings, nights 10/6 lower.
    for (var d = 1; d <= 31; d++) {
      all.add(r(id++, '2026-10-${d.toString().padLeft(2, '0')} 07:00', 140, 90, 75));
      all.add(r(id++, '2026-10-${d.toString().padLeft(2, '0')} 21:00', 130, 85, 72));
    }
    for (var d = 1; d <= 30; d++) {
      final m = 136 - ((d - 1) * 14 / 29).round();
      all.add(r(id++, '2026-11-${d.toString().padLeft(2, '0')} 07:00', m, 86, 70));
      all.add(r(id++, '2026-11-${d.toString().padLeft(2, '0')} 21:00', m - 10, 80, 66));
    }
    final s = BpStats.of(all, DateTime(2026, 11, 1), DateTime(2026, 11, 30));
    final c = BpComparison.of(all, s);
    expect(bpDiffText(bpDiff(s.morning, s.night)!), '+10/+6');
    expect(c.previous.all.count, 60, reason: 'the 30 days before: 1–31 Oct minus 1 Oct');
    expect(bpDiff(s.all, c.previous.all)!.sys, lessThan(0), reason: 'November is lower than October');
    expect(c.firstLabel, '1 Nov–7 Nov');
    expect(c.lastLabel, '24 Nov–30 Nov');
    expect(c.firstWeek.sys, greaterThan(c.lastWeek.sys));
    expect(c.months.map((m) => '${m.month}'), ['10', '11'], reason: 'the period month plus earlier months with data');
    expect(c.months.first.all.text, '135/88');
    expect(c.weekdays.values.where((a) => a.count > 0).length, 7);
    expect(c.sysSd, isNotNull);
    expect(c.dayToDay, closeTo(14 / 29, 0.2), reason: 'daily averages fall by about half a point a day');
    expect(bpDiffText((sys: 0, dia: -3, pulse: 0)), '0/−3');
  });
}
