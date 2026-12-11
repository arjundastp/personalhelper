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
}
