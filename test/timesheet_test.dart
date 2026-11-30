import 'package:flutter_test/flutter_test.dart';
import 'package:remindly/team/timesheet.dart';

void main() {
  DateTime d(String s) => DateTime.parse(s);

  group('working days and salary date', () {
    test('2nd and 4th Saturdays and Sundays are off; 1st, 3rd and 5th Saturdays work', () {
      // November 2026: Saturdays 7, 14, 21, 28.
      expect(isWorkingDay(d('2026-11-07')), isTrue);
      expect(isWorkingDay(d('2026-11-14')), isFalse);
      expect(isWorkingDay(d('2026-11-21')), isTrue);
      expect(isWorkingDay(d('2026-11-28')), isFalse);
      expect(isWorkingDay(d('2026-11-29')), isFalse); // Sunday
      expect(isWorkingDay(d('2026-11-30')), isTrue); // Monday
      expect(isWorkingDay(d('2026-11-30'), holidays: {'2026-11-30'}), isFalse);
    });

    test('salary date is the last working day', () {
      expect(salaryDate(2026, 11), d('2026-11-30')); // Monday
      expect(salaryDate(2026, 12), d('2026-12-31')); // Thursday
      expect(salaryDate(2026, 5), d('2026-05-30')); // 31 May is Sunday -> Saturday 30 (5th Saturday, working)
      expect(salaryDate(2027, 2), d('2027-02-26')); // 28 Feb Sunday, 27 Feb is the 4th Saturday -> Friday 26
      expect(salaryDate(2026, 12, holidays: {'2026-12-31'}), d('2026-12-30'));
    });
  });

  group('period', () {
    test('the salary date itself counts for next month', () {
      final p = periodFor(d('2026-11-30'));
      expect(p.month, 12);
      expect(p.start, d('2026-11-30'));
      expect(p.end, d('2026-12-30'));
      expect(p.salary, d('2026-12-31'));
    });

    test('before the salary date: from last month\'s salary date', () {
      final p = periodFor(d('2026-11-25'));
      expect(p.month, 11);
      expect(p.start, d('2026-10-31')); // 31 Oct 2026 is the 5th Saturday: a working day
      expect(p.end, d('2026-11-29'));
    });
  });

  group('hours', () {
    Timesheet ts({Map<String, double> hours = const {}, List<Map<String, Object>> leaves = const [], String asOf = '2026-11-24'}) =>
        Timesheet.fromJson({
          'asOf': asOf,
          'days': [for (final e in hours.entries) {'date': e.key, 'hours': e.value}],
          'leaves': leaves,
          'holidays': [],
        })!;

    test('paid leave adds 6.8 h, half day 3.4 h, leave without pay adds nothing', () {
      final s = computeHours(
        ts(hours: {'2026-11-02': 8, '2026-11-03': 7.5}, leaves: [
          {'date': '2026-11-04', 'type': 'Casual Leave'},
          {'date': '2026-11-05', 'type': 'Sick Leave', 'half': true},
          {'date': '2026-11-06', 'type': 'Leave Without Pay'},
          {'date': '2026-11-09', 'type': 'Festive Leave', 'status': 'rejected'},
        ]),
        d('2026-11-25 10:00:00'),
      );
      expect(s.logged, 15.5);
      expect(s.leaveCredit, closeTo(10.2, 1e-9));
      expect(s.total, closeTo(25.7, 1e-9));
      expect(s.leaves.length, 3, reason: 'rejected leave is ignored');
    });

    test('hours outside the period are not counted', () {
      final s = computeHours(ts(hours: {'2026-10-30': 8, '2026-10-31': 6, '2026-11-02': 8}), d('2026-11-25 10:00:00'));
      expect(s.logged, 14); // 31 Oct (previous salary date) onwards
    });

    test('per-day need counts today only when it is still open', () {
      // 25 Nov (Wed); period ends 29 Nov. Working days after today: 26, 27 (28 = 4th Sat, 29 Sun).
      final open = computeHours(ts(hours: {'2026-11-02': 140}), d('2026-11-25 10:00:00'));
      expect(open.workdaysLeft, 2);
      expect(open.todayOpen, isTrue);
      expect(open.needFor(minHours), 10);
      expect(open.perDayFor(minHours), closeTo(10 / 3, 1e-9));
      expect(open.atRisk, isFalse);
      final logged = computeHours(ts(hours: {'2026-11-02': 140, '2026-11-25': 4}, asOf: '2026-11-25'), d('2026-11-25 18:00:00'));
      expect(logged.todayOpen, isFalse);
      expect(logged.perDayFor(minHours), 3);
    });

    test('planned leave later in the period counts toward the projection and is not a day to work', () {
      final s = computeHours(ts(hours: {'2026-11-02': 140}, leaves: [{'date': '2026-11-27', 'type': 'Vacation Leave'}]), d('2026-11-25 10:00:00'));
      expect(s.plannedLeaveCredit, closeTo(6.8, 1e-9));
      expect(s.workdaysLeft, 1);
      expect(s.needFor(minHours), closeTo(3.2, 1e-9));
    });

    test('at risk when the minimum needs more than 8 h a day', () {
      final s = computeHours(ts(hours: {'2026-11-02': 100}), d('2026-11-25 10:00:00'));
      expect(s.atRisk, isTrue);
      expect(s.minMet, isFalse);
    });
  });
}
