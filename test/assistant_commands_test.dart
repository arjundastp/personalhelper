import 'package:flutter_test/flutter_test.dart';
import 'package:remindly/assistant/commands.dart';

void main() {
  final now = DateTime(2026, 12, 4, 10, 15); // Friday 10:15 AM

  T p<T extends Command>(String s) {
    final c = parse(s, now);
    expect(c, isA<T>(), reason: '"$s" parsed as ${c.runtimeType}');
    return c as T;
  }

  group('reminders', () {
    test('at a time today, keeps your capitals', () {
      final c = p<CreateReminder>('Remind me to call Ravi at 6 pm');
      expect(c.title, 'Call Ravi');
      expect(c.at, DateTime(2026, 12, 4, 18));
    });
    test('"at 6" means the next 6 o\'clock still ahead', () {
      expect(p<CreateReminder>('remind me to stretch at 6').at, DateTime(2026, 12, 4, 18));
      expect(p<CreateReminder>('remind me to stretch at 11').at, DateTime(2026, 12, 4, 11));
      expect(p<CreateReminder>('remind me to stretch at 9').at, DateTime(2026, 12, 4, 21));
    });
    test('in N minutes, tomorrow, weekday, polite openers', () {
      expect(p<CreateReminder>('Hey DayMate, can you please remind me in 20 minutes to drink water?').at, now.add(const Duration(minutes: 20)));
      final t = p<CreateReminder>('remind me tomorrow at 9:30 am to pay the electricity bill');
      expect(t.at, DateTime(2026, 12, 5, 9, 30));
      expect(t.title, 'Pay the electricity bill');
      expect(p<CreateReminder>('set a reminder for monday to submit the form').at, DateTime(2026, 12, 7, 9));
      expect(p<CreateReminder>('remind me tonight at 8 to call mom').at, DateTime(2026, 12, 4, 20));
    });
    test('a reminder without any time is not guessed', () {
      expect(parse('remind me to buy milk', now), isA<Unknown>());
    });
  });

  group('alarms and timers', () {
    test('alarm', () {
      final a = p<SetAlarm>('set an alarm for 6:30 am');
      expect((a.hour, a.minute), (6, 30));
      expect(a.when, DateTime(2026, 12, 5, 6, 30));
      final w = p<SetAlarm>('wake me up at 7');
      expect((w.hour, w.minute), (19, 0)); // 7 AM passed today -> 7 PM
      expect(p<SetAlarm>('alarm at 5 am for gym').label, 'gym');
    });
    test('timer', () {
      expect(p<SetTimer>('set a timer for 10 minutes').seconds, 600);
      expect(p<SetTimer>('timer for 1 hour 30 minutes').seconds, 5400);
      final t = p<SetTimer>('5 minute timer for tea');
      expect(t.seconds, 300);
      expect(t.label, 'tea');
      expect(p<SetTimer>('start a timer for half an hour').seconds, 1800);
    });
  });

  group('daily sprint', () {
    test('add a task', () {
      final a = p<AddTask>('add review the PR to today');
      expect(a.text, 'Review the PR');
      expect(a.date, DateTime(2026, 12, 4));
      expect(p<AddTask>('add book tickets to tomorrow').date, DateTime(2026, 12, 5));
      expect(p<AddTask>('add task update Jira tomorrow').text, 'Update Jira');
    });
    test('complete a task', () {
      expect(p<CompleteTask>('mark the slides task as done').query, 'slides');
      expect(p<CompleteTask>('I finished the weekly report').query, 'weekly report');
      expect(p<CompleteTask>('tick off review PR').query, 'review pr');
    });
    test('leave', () {
      final l = p<MarkLeave>('mark tomorrow as leave');
      expect(l.date, DateTime(2026, 12, 5));
      expect(l.type, 'leave');
      expect(p<MarkLeave>("I'm on half day today").type, 'half');
    });
    test('note keeps the text as said', () {
      expect(p<AddNote>('Take a note that the demo moved to Friday').text, 'The demo moved to Friday');
      expect(p<AddNote>('note: ask IT about the laptop').text, 'Ask IT about the laptop');
    });
  });

  group('blood pressure', () {
    test('logging in different ways', () {
      LogBp b(String x) => p<LogBp>(x);
      expect([b('BP 128 over 84 pulse 72').sys, b('BP 128 over 84 pulse 72').dia, b('BP 128 over 84 pulse 72').pulse], [128, 84, 72]);
      expect(b('log blood pressure 130/85, heart rate 70').pulse, 70);
      expect(b('my bp is 118/76').pulse, 0);
      expect(b('120/80 pulse 65').sys, 120);
    });
    test('questions about it', () {
      expect(p<Ask>("what's my blood pressure").topic, Topic.bp);
      expect(p<Ask>('how is my bp this week').topic, Topic.bp);
    });
  });

  group('questions', () {
    test('topics', () {
      expect(p<Ask>("what's on today").topic, Topic.today);
      expect(p<Ask>('what do I have tomorrow').topic, Topic.tomorrow);
      expect(p<Ask>('how many hours do I still need').topic, Topic.hours);
      expect(p<Ask>('what did Ravi ask me yesterday').topic, Topic.teams);
      expect(p<Ask>('anything about pulse').topic, Topic.teams);
      expect(p<Ask>('show my reminders').topic, Topic.reminders);
      expect(p<Ask>('how are my goals').topic, Topic.goals);
      expect(p<Ask>('help').topic, Topic.help);
    });
    test('anything else is unknown (left to the on-device model)', () {
      expect(parse('write a poem about rain', now), isA<Unknown>());
    });
  });
}
