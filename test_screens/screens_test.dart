import 'dart:math' as math;
// Renders the main screens with sample data into PNGs for visual review.
// Run: flutter test test_screens --update-goldens   (images land in test_screens/goldens/)
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remindly/main.dart';
import 'package:remindly/models.dart';
import 'package:remindly/screens/edit_screen.dart';
import 'package:remindly/screens/history_screen.dart';
import 'package:remindly/screens/home_screen.dart';
import 'package:remindly/screens/settings_screen.dart';
import 'package:remindly/screens/sound_picker_screen.dart';
import 'package:remindly/assistant/assistant_screen.dart';
import 'package:remindly/assistant/assistant_state.dart';
import 'package:remindly/health/bp.dart';
import 'package:remindly/health/health_screen.dart';
import 'package:remindly/health/health_state.dart';
import 'package:remindly/health/report_screen.dart';
import 'package:remindly/screens/shell.dart';
import 'package:remindly/sprint/note_editor.dart';
import 'package:remindly/sprint/notes_state.dart';
import 'package:remindly/sprint/review_screen.dart';
import 'package:remindly/sprint/sprint_settings_screen.dart';
import 'package:remindly/state.dart';
import 'package:remindly/team/hours_card.dart';
import 'package:remindly/team/team_screen.dart';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

final now = DateTime.now();
int at(Duration d) => now.add(d).millisecondsSinceEpoch;
DateTime todayAt(int h, int m) => DateTime(now.year, now.month, now.day, h, m);

List<Map<String, dynamic>> sampleReminders = [
  {'id': 1, 'title': 'Take blood pressure tablet', 'notes': '1 tablet after breakfast', 'category': 'medicine', 'startDate': isoDate(now), 'hour': 9, 'minute': 0, 'repeat': {'type': 'daily', 'interval': 1}, 'enabled': true, 'nextTrigger': at(const Duration(minutes: 42)), 'snoozeMinutes': 10, 'soundName': 'Soft Bells'},
  {'id': 2, 'title': 'Drink a glass of water', 'category': 'water', 'startDate': isoDate(now), 'hour': 8, 'minute': 0, 'repeat': {'type': 'hourly', 'interval': 120, 'windowEnd': 1320}, 'enabled': true, 'nextTrigger': at(const Duration(hours: 1, minutes: 50))},
  {'id': 3, 'title': 'Renew vehicle pollution certificate', 'category': 'vehicle', 'startDate': isoDate(now.add(const Duration(days: 12))), 'hour': 10, 'minute': 0, 'repeat': {'type': 'monthly', 'interval': 6}, 'enabled': true, 'nextTrigger': at(const Duration(days: 12))},
  {'id': 4, 'title': 'Morning walk', 'category': 'exercise', 'startDate': isoDate(now), 'hour': 6, 'minute': 30, 'repeat': {'type': 'weekly', 'interval': 1, 'weekdays': [1, 2, 3, 4, 5]}, 'soundOn': false, 'enabled': true, 'nextTrigger': at(const Duration(days: 1, hours: 3))},
  {'id': 5, 'title': "Amma's birthday", 'category': 'birthday', 'startDate': isoDate(now.add(const Duration(days: 4))), 'hour': 8, 'minute': 0, 'repeat': {'type': 'yearly', 'interval': 1}, 'enabled': true, 'nextTrigger': at(const Duration(days: 4))},
  {'id': 6, 'title': 'Pay electricity bill', 'category': 'bills', 'startDate': isoDate(now), 'hour': 11, 'minute': 0, 'repeat': {'type': 'monthly', 'interval': 1}, 'enabled': false},
  {'id': 7, 'title': 'Dentist appointment', 'category': 'doctor', 'startDate': isoDate(now.subtract(const Duration(days: 2))), 'hour': 16, 'minute': 0, 'repeat': {'type': 'once'}, 'enabled': false, 'lastFired': at(const Duration(days: -2))},
];

Map<String, dynamic> settings = {
  'defaultSoundUri': 'remindly-tune://gentle_chime', 'defaultSoundName': 'Gentle Chime', 'ringMinutes': 2, 'autoRepeat': 3,
  'snoozeMinutes': 10, 'gradualVolume': true, 'ensureVolume': true, 'minVolume': 70, 'overrideDnd': true, 'vibrate': true,
  'appLock': false, 'themeMode': 'system', 'largeText': false, 'onboarded': true,
};
Map<String, bool> perms = {'notifications': true, 'fullScreen': true, 'exactAlarm': true, 'battery': false, 'dnd': false, 'overlay': false};

List<Map<String, dynamic>> history = [
  {'reminderId': 2, 'title': 'Drink a glass of water', 'category': 'water', 'dueAt': at(const Duration(hours: -2)), 'at': at(const Duration(hours: -1)), 'status': 'missed', 'seen': false},
  {'reminderId': 1, 'title': 'Take blood pressure tablet', 'category': 'medicine', 'dueAt': at(const Duration(hours: -23)), 'at': at(const Duration(hours: -23)), 'status': 'done', 'seen': true},
  {'reminderId': 2, 'title': 'Drink a glass of water', 'category': 'water', 'dueAt': at(const Duration(hours: -4)), 'at': at(const Duration(hours: -4)), 'status': 'snoozed', 'seen': true},
  {'reminderId': 2, 'title': 'Drink a glass of water', 'category': 'water', 'dueAt': at(const Duration(hours: -6)), 'at': at(const Duration(hours: -6)), 'status': 'auto_snoozed', 'seen': true},
];

String iso(DateTime d) => isoDate(d);
DateTime ago(int days) => DateTime(now.year, now.month, now.day).subtract(Duration(days: days));

Map<String, dynamic> sprintJson({bool enabled = true}) {
  var id = 1;
  Map<String, dynamic> t(String text, DateTime d, String status, {String? from, int? movedId, String? note}) =>
      {'id': id++, 'text': text, 'date': iso(d), 'status': status, 'from': from, 'movedId': movedId, 'note': note};
  return {
    'enabled': enabled, 'morningOn': true, 'morningMin': 630, 'eveningOn': true, 'eveningMin': 1110,
    'workdays': [1, 2, 3, 4, 5, 6, 7], 'soundOn': true, 'nextId': 100,
    'tasks': [
      t('Reply to client emails', now, 'done'),
      t('Review Ravi’s pull request', now, 'partial', note: 'API changes reviewed; UI part left'),
      t('Prepare slides for 3 PM meeting', now, 'open'),
      t('Fix login bug', now, 'open', from: 'Moved from ${['Mon','Tue','Wed','Thu','Fri','Sat','Sun'][ago(1).weekday - 1]}'),
      t('Send weekly report', now, 'open'),
      t('Fix login bug', ago(1), 'not', movedId: 4),
      t('Update test cases', ago(1), 'done'),
      t('Team sync notes', ago(1), 'partial', note: 'Shared action items; minutes still to write'),
      t('Plan sprint backlog', ago(1), 'done'),
      t('Write release notes', ago(2), 'done'),
      t('Clean up old test data', ago(2), 'paused'),
      t('Call vendor', ago(6), 'done'),
      t('Expense report', ago(6), 'not'),
      for (var d = 7; d < 34; d++)
        if (ago(d).weekday <= 5)
          for (var k = 0; k < 2 + (d * 7) % 4; k++)
            t(k == 0 && d % 3 == 0 ? 'Expense report' : 'Task $d-$k', ago(d),
                ((d * 31 + k * 17) % 10) < (ago(d).weekday == 2 ? 9 : 6) ? 'done' : (((d + k) % 3 == 0) ? 'paused' : 'not')),
    ],
    'parked': [
      {'id': 50, 'text': 'Update the onboarding document', 'pausedOn': iso(ago(1))},
      {'id': 51, 'text': 'Clean up old test data', 'pausedOn': iso(ago(2))},
      {'id': 52, 'text': 'Ask IT about new laptop', 'pausedOn': iso(ago(6))},
    ],
    'reviewed': [iso(ago(1)), iso(ago(2))],
    'leaves': {
      iso(ago(3)): {'type': 'leave', 'note': 'Sick'},
      iso(ago(10)): {'type': 'holiday', 'note': 'Diwali'},
      iso(ago(15)): {'type': 'half', 'note': null},
    },
    'goals': [
      {'id': 70, 'title': 'Get AWS Solutions Architect certified', 'why': 'Needed for the cloud migration project lead role',
       'targetDate': '2027-03-31', 'progress': 60, 'status': 'active', 'createdOn': iso(ago(60)), 'notes': [
         {'date': iso(ago(2)), 'text': 'Finished practice exam 2 – scored 74%', 'progress': 60},
         {'date': iso(ago(20)), 'text': 'Completed networking and storage modules', 'progress': 45},
         {'date': iso(ago(45)), 'text': 'Booked the course and set a study plan', 'progress': 10},
       ]},
      {'id': 71, 'title': 'Reduce API p95 latency below 300 ms', 'why': '', 'targetDate': '2026-12-31', 'progress': 35,
       'status': 'active', 'createdOn': iso(ago(40)), 'notes': [{'date': iso(ago(9)), 'text': 'Added caching to search', 'progress': 35}]},
      {'id': 72, 'title': 'Onboard two new team members', 'why': '', 'targetDate': null, 'progress': 100, 'status': 'done',
       'createdOn': iso(ago(90)), 'notes': [{'date': iso(ago(30)), 'text': 'Both shipped their first feature', 'progress': 100}]},
    ],
    'achievements': [
      {'id': 80, 'title': 'Shipped the new login flow', 'details': 'Sign-in errors down 40%; zero downtime release', 'date': iso(ago(4)), 'category': 'delivery', 'goalId': null},
      {'id': 81, 'title': 'Cut search latency by 35%', 'details': 'Redis cache + query tuning', 'date': iso(ago(9)), 'category': 'quality', 'goalId': 71},
      {'id': 82, 'title': 'Mentored two new joiners', 'details': '', 'date': iso(ago(30)), 'category': 'teamwork', 'goalId': 72},
      {'id': 83, 'title': 'Spot award for incident handling', 'details': 'Led the Sev-1 bridge on a weekend', 'date': iso(ago(41)), 'category': 'recognition', 'goalId': null},
    ],
  };
}

bool sprintOn = false;
Map<String, dynamic> teamJson = {};
bool healthOn = false;

/// 30 days of morning and night readings: mornings a little higher, a few high days, two notes.
Map<String, dynamic> healthJson() {
  final rs = <Map<String, dynamic>>[];
  var id = 1;
  for (var d = 74; d >= 0; d--) {
    final day = ago(d);
    for (final night in [false, true]) {
      if (d == 0 && night) continue; // tonight not logged yet
      if (d == 12 && !night) continue; // a missed morning
      final wobble = ((d * 37 + (night ? 11 : 0)) % 13) - 6;
      final trend = (74 - d) * -0.2; // slowly improving over ~2.5 months
      final sys = (night ? 128 : 140) + wobble + trend.round() + (d == 20 && !night ? 14 : 0);
      final dia = (night ? 81 : 89) + (wobble / 2).round() + (trend / 2).round() + (d == 20 && !night ? 6 : 0);
      final at = DateTime(day.year, day.month, day.day, night ? 21 : 7, night ? 40 : 15 + (d % 4) * 5);
      rs.add({'id': id++, 'at': at.millisecondsSinceEpoch, 'sys': sys, 'dia': dia, 'pulse': 68 + ((d * 7) % 9) - (night ? 3 : 0),
        'slot': night ? 'night' : 'morning', 'note': d == 20 && !night ? 'Before medicine, slept badly' : (d == 6 && night ? 'After walk' : '')});
    }
  }
  return {'enabled': healthOn, 'morningOn': true, 'morningMin': 480, 'nightOn': true, 'nightMin': 1260, 'nextId': id, 'readings': rs};
}

List<Map<String, dynamic>> get sampleNotes => [
      {'id': 1, 'date': iso(now), 'title': 'Pulse release plan', 'text': 'Freeze on Wednesday 6 PM.\nAsk Ravi about the payment fix.', 'pages': 1, 'hasInk': true,
       'updatedAt': at(const Duration(hours: -1))},
      {'id': 2, 'date': iso(now), 'title': 'Call with vendor', 'text': 'Laptop delivery next week. Invoice to finance.', 'pages': 1, 'hasInk': false,
       'updatedAt': at(const Duration(hours: -3))},
      {'id': 3, 'date': iso(ago(2)), 'title': '', 'text': '', 'pages': 2, 'hasInk': true, 'updatedAt': at(const Duration(days: -2))},
    ];

/// Handwriting-like strokes: looping "words" on ruled lines, an underline, a box, an arrow, a tick and a highlight.
List<List<Map<String, dynamic>>> sampleInk(int id) {
  Map<String, dynamic> stroke(List<(double, double)> pts, {String c = 'ink', double w = 0.006, bool pressure = true}) => {
        'c': c,
        'w': w,
        'p': [for (final p in pts) ...[p.$1, p.$2]],
        if (pressure) 'f': [for (var i = 0; i < pts.length; i++) 40 + (30 * math.sin(i / 3)).round()],
      };
  List<(double, double)> word(double x, double y, double len, {int seed = 1}) => [
        for (var t = 0.0; t <= len; t += 0.004)
          (x + t + 0.012 * math.cos(t * 95 + seed), y - 0.018 * math.sin(t * 95 + seed).abs() * (1 + 0.5 * math.sin(t * 13 + seed))),
      ];
  final lines = [0.19, 0.265, 0.34, 0.415];
  final page = <Map<String, dynamic>>[
    stroke([for (var t = 0.0; t <= 1; t += 0.05) (0.06 + 0.34 * t, lines[0] + 0.022)], c: 'marker', w: 0.04, pressure: false),
    stroke(word(0.07, lines[0], 0.13, seed: 1)),
    stroke(word(0.23, lines[0], 0.16, seed: 2)),
    stroke([for (var t = 0.0; t <= 1; t += 0.05) (0.07 + 0.33 * t, lines[0] + 0.012 + 0.003 * math.sin(t * 9))], c: 'blue', w: 0.004),
    stroke(word(0.07, lines[1], 0.2, seed: 3)),
    stroke(word(0.30, lines[1], 0.12, seed: 4)),
    stroke(word(0.45, lines[1], 0.18, seed: 5)),
    stroke([(0.07, lines[2] - 0.01), (0.085, lines[2]), (0.11, lines[2] - 0.03)], c: 'green', w: 0.007),
    stroke(word(0.14, lines[2], 0.24, seed: 6)),
    stroke(word(0.41, lines[2], 0.1, seed: 7)),
    stroke([(0.07, lines[3] - 0.012), (0.09, lines[3] - 0.012)], w: 0.007),
    stroke(word(0.12, lines[3], 0.15, seed: 8)),
    stroke(word(0.30, lines[3], 0.2, seed: 9)),
    stroke([(0.60, 0.50), (0.92, 0.50), (0.92, 0.70), (0.60, 0.70), (0.60, 0.50)], c: 'red', w: 0.005),
    stroke(word(0.64, 0.61, 0.22, seed: 10), c: 'red'),
    stroke([for (var t = 0.0; t <= 1; t += 0.05) (0.30 + 0.28 * t, 0.53 + 0.05 * math.sin(t * 3.1))], w: 0.005),
    stroke([(0.55, 0.555), (0.585, 0.585), (0.55, 0.605)], w: 0.005),
  ];
  return id == 3 ? [page.sublist(4), page.sublist(0, 4)] : [page];
}

Map<String, dynamic> teamSample() => {
      'enabled': true,
      'mode': 'graph',
      'tenantId': '00000000-0000-0000-0000-000000000000',
      'clientId': '11111111-1111-1111-1111-111111111111',
      'account': 'you@company.example',
      'lastTestPull': null,
      'lastDiagnostics': {
        'toolsTotal': 25,
        'toolsAllowed': ['ListChats', 'ListChatMessages', 'GetChatMessage', 'ListTeams', 'ListChannels', 'ListChannelMessages'],
        'toolsBlocked': 19,
        'model': 'Gemini Nano (on this phone)',
      },
      'summaries': [
        {
          'date': iso(ago(1)),
          'generatedAt': at(const Duration(hours: -3)),
          'highlights': [
            'Platform team: Release 4.2 moved to Thursday after QA found an Android payment bug.',
            'On-call: December rota published; you are on call 7–13 Dec.',
            'Client demo prep: Demo went well; export feature wanted next sprint.',
          ],
          'actions': [
            {'text': 'Ravi: Arjun, can you review the payment fix PR before stand-up?', 'source': 'Platform team'},
          ],
          'chats': [
            {'name': 'Platform team', 'count': 82, 'points': ['Android payment regression found in QA.', 'Fix PR is up and needs two reviews.', 'Release moved to Thursday; main freezes Wednesday 6 PM.']},
            {'name': 'Meera Iyer', 'count': 14, 'points': ['Needs sprint estimates by Tuesday 5 PM.']},
            {'name': 'Client demo prep', 'count': 57, 'points': ['Client liked the new dashboard.', 'Asked for CSV and PDF export.']},
          ],
          'diagnostics': {'messages': 153, 'model': 'Gemini Nano (on this phone)'},
          'timesheet': {
            'source': 'Fantacode ERP',
            'asOf': '2026-11-23',
            'days': [
              for (var d = DateTime(2026, 10, 31); d.isBefore(DateTime(2026, 11, 24)); d = d.add(const Duration(days: 1)))
                if (d.weekday != 7 && !(d.weekday == 6 && (d.day == 14)) && d.day != 5 && d.day != 6) {'date': iso(d), 'hours': 6.5 + (d.day % 4) * 0.5},
            ],
            'leaves': [
              {'date': '2026-11-05', 'type': 'Casual Leave', 'status': 'approved'},
              {'date': '2026-11-06', 'type': 'Sick Leave', 'half': true, 'status': 'approved'},
              {'date': '2026-11-27', 'type': 'Vacation Leave', 'status': 'approved'},
            ],
            'holidays': [],
          },
        },
      ],
    };

void mockNative({bool empty = false}) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('remindly/native'),
    (call) async => switch (call.method) {
      'getReminders' => jsonEncode(empty ? [] : sampleReminders),
      'getSettings' => jsonEncode(settings),
      'getSprint' => jsonEncode(sprintJson(enabled: sprintOn)),
      'saveSprint' => null,
      'getTeam' => jsonEncode(teamJson),
      'getHealth' => jsonEncode(healthJson()),
      'saveTeam' => null,
      'takeLaunchAction' => null,
      'notesGet' => jsonEncode(sampleNotes),
      'inkGet' => jsonEncode(sampleInk(call.arguments as int)),
      'widgetCount' => 1,
      'getHistory' => jsonEncode(empty ? [] : history),
      'permissions' => jsonEncode(perms),
      'deviceInfo' => jsonEncode({'manufacturer': 'Xiaomi', 'sdk': 35}),
      'previewOccurrences' => jsonEncode([for (var i = 1; i <= 3; i++) todayAt(8, 0).add(Duration(hours: 2 * i + 6)).millisecondsSinceEpoch]),
      'getSounds' => jsonEncode({
          'app': [for (final e in bundledSoundNames.entries) {'uri': 'remindly-tune://${e.key}', 'title': e.value, 'group': 'app'}],
          'alarm': [for (final t in ['Argon', 'Barium', 'Carbon', 'Helium', 'Krypton', 'Neon', 'Osmium', 'Platinum']) {'uri': 'content://media/internal/audio/media/$t', 'title': t, 'group': 'alarm'}],
          'ringtone': [], 'notification': [],
        }),
      _ => null,
    },
  );
}

Future<void> shot(WidgetTester tester, String name, Widget home, {ThemeMode mode = ThemeMode.light, bool empty = false}) async {
  mockNative(empty: empty);
  await tester.runAsync(() => AppState.instance.init());
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.625;
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light, fontFamily: 'Roboto'),
    darkTheme: buildTheme(Brightness.dark, fontFamily: 'Roboto'),
    themeMode: mode,
    home: home,
  ));
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
  await tester.pumpAndSettle();
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
}

void main() {
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter'}/bin/cache/artifacts/material_fonts';
    await loadFont('Roboto', ['Regular', 'Medium', 'Bold', 'Black', 'Light'].map((w) => '$fonts/Roboto-$w.ttf').toList());
    await loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
    ui.PlatformDispatcher.instance;
  });

  testWidgets('home', (t) => shot(t, '1_home', const HomeScreen()));
  testWidgets('team setup', (t) async {
    teamJson = {'enabled': true};
    await shot(t, 't1_team_setup', const TeamScreen());
    teamJson = {};
  });
  testWidgets('team summary', (t) async {
    teamJson = teamSample();
    sprintOn = true;
    await shot(t, 't2_team_summary', const Shell());
    await t.tap(find.text('More').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Team summary').last);
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/t2_team_summary.png'));
    sprintOn = false;
    teamJson = {};
  });
  testWidgets('team endpoint summary', (t) async {
    final sample = teamSample();
    for (final m in sample['summaries'] as List) {
      (m as Map)['diagnostics'] = {'messages': 153, 'model': 'Claude routine'};
    }
    teamJson = {...sample, 'mode': 'endpoint', 'endpointUrl': 'https://daymate-summary.example.workers.dev', 'readKey': 'r' * 40, 'lastFetched': DateTime.now().millisecondsSinceEpoch, 'serverOk': true, 'serverMs': 142, 'serverChecked': DateTime.now().millisecondsSinceEpoch};
    await shot(t, 't5_team_endpoint', const TeamScreen());
    teamJson = {};
  });
  testWidgets('team settings endpoint', (t) async {
    teamJson = {...teamSample(), 'mode': 'endpoint', 'endpointUrl': 'https://daymate-summary.example.workers.dev', 'readKey': 'r' * 40, 'serverOk': false, 'serverChecked': DateTime.now().millisecondsSinceEpoch};
    await shot(t, 't6_team_settings_endpoint', const TeamSettingsScreen());
    teamJson = {};
  });
  testWidgets('team settings', (t) async {
    teamJson = teamSample();
    await shot(t, 't3_team_settings', const TeamSettingsScreen());
    teamJson = {};
  });
  group('daily sprint', () {
    setUp(() => sprintOn = true);
    tearDown(() => sprintOn = false);
    testWidgets('settings extras', (t) async {
      await shot(t, 's0_settings_extras', const SettingsScreen());
      await t.drag(find.byType(ListView).first, const Offset(0, -900));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/s0_settings_extras.png'));
    });
    testWidgets('shell reminders', (t) async {
      await shot(t, 's1_shell_reminders', const Shell());
      await t.tap(find.text('Reminders').last);
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/s1_shell_reminders.png'));
    });
    testWidgets('home', (t) async {
      hoursClock = () => DateTime(2026, 11, 24, 15);
      teamJson = {...teamSample(), 'mode': 'endpoint', 'endpointUrl': 'https://x.example.workers.dev', 'readKey': 'r' * 40, 'lastFetched': DateTime.now().millisecondsSinceEpoch};
      settings['userName'] = 'Arjun';
      await shot(t, 'h1_home', const Shell());
      await t.tap(find.text('November hours'));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/h3_hours_details.png'));
      hoursClock = DateTime.now;
      settings.remove('userName');
      teamJson = {};
    });
    testWidgets('assistant empty', (t) async {
      AssistantState.instance
        ..messages.clear()
        ..ai = 'downloadable';
      await shot(t, 'a1_assistant', const AssistantScreen());
    });
    testWidgets('assistant conversation', (t) async {
      final a = AssistantState.instance
        ..messages.clear()
        ..ai = 'available';
      a.messages.addAll([
        AssistantMessage.user("What's on today?"),
        AssistantMessage.reply('1 of 5 tasks done. Still to do: Review Ravi’s pull request; Prepare slides for 3 PM meeting; Fix login bug; Send weekly report.'),
        AssistantMessage.user('Remind me to call Mom at 6 pm'),
        AssistantMessage.reply("OK, I'll remind you to call Mom today at 6:00 PM.", done: 'Reminder added', undo: () async {}),
        AssistantMessage.user('I need to boil an egg'),
        AssistantMessage.reply('Timer started for 7 minutes.', done: 'Timer started', viaAi: true),
        AssistantMessage.user('What did Ravi ask me?'),
        AssistantMessage.reply('For you (yesterday): Ravi: Arjun, can you review the payment fix PR before stand-up? (Platform team).'),
      ]);
      await shot(t, 'a2_assistant_chat', const AssistantScreen());
      a.messages.clear();
    });
    group('health', () {
      setUp(() => healthOn = true);
      tearDown(() => healthOn = false);
      testWidgets('health tab', (t) => shot(t, 'b1_health', const HealthScreen()));
      testWidgets('health tab dark', (t) => shot(t, 'b2_health_dark', const HealthScreen(), mode: ThemeMode.dark));
      testWidgets('log reading', (t) async {
        await shot(t, 'b3_log_reading', const HealthScreen());
        await t.tap(find.text('Log reading'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField).at(0), '128');
        await t.enterText(find.byType(TextField).at(1), '84');
        await t.enterText(find.byType(TextField).at(2), '72');
        await t.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/b3_log_reading.png'));
      });
      testWidgets('report preview', (t) => shot(t, 'b4_report_preview', const BpReportScreen()));
      testWidgets('report pages at A4', (t) async {
        mockNative();
        await t.runAsync(() => AppState.instance.init());
        final h = HealthState.instance;
        final s = BpStats.of(h.readings, DateTime.now().subtract(const Duration(days: 29)), DateTime.now());
        final pages = bpReportPages(s, all: h.readings, name: 'Arjun', now: DateTime.now());
        t.view.physicalSize = const Size(595 * 2, 842 * 2);
        t.view.devicePixelRatio = 2;
        for (var i = 0; i < 2; i++) {
          await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Brightness.light, fontFamily: 'Roboto'), home: pages[i]));
          await t.pumpAndSettle();
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/b5_report_page${i + 1}.png'));
        }
      });
    });
    testWidgets('home dark, no name', (t) async {
      await shot(t, 'h2_home_dark', const Shell(), mode: ThemeMode.dark);
    });
    testWidgets('sprint today', (t) async {
      await shot(t, 's2_sprint_today', const Shell());
      await t.tap(find.text('Sprint').last);
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/s2_sprint_today.png'));
    });
    testWidgets('review', (t) async {
      await shot(t, 's3_review', ReviewScreen(date: iso(now)));
      await t.tap(find.text('Not done').first);
      await t.tap(find.text('Paused').at(2));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/s3_review.png'));
    });
    Future<void> sprintTab(WidgetTester t, String name, String tab, {ThemeMode mode = ThemeMode.light, bool thirty = false}) async {
      await shot(t, name, const Shell(), mode: mode);
      await t.tap(find.text('Sprint').last);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(tab));
      await t.pumpAndSettle();
      await t.tap(find.text(tab));
      await t.pumpAndSettle();
      if (thirty) {
        await t.tap(find.text('30 days'));
        await t.pumpAndSettle();
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    }
    testWidgets('parked', (t) => sprintTab(t, 's4_parked', 'PARKED'));
    testWidgets('notes', (t) => sprintTab(t, 'n1_notes', 'NOTES'));
    testWidgets('note editor', (t) async {
      await NotesState.instance.load();
      await shot(t, 'n2_note_editor', NoteEditorScreen(note: NotesState.instance.byId(1)!));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/n2_note_editor.png'));
    });
    testWidgets('note editor dark', (t) async {
      await NotesState.instance.load();
      await shot(t, 'n3_note_editor_dark', NoteEditorScreen(note: NotesState.instance.byId(1)!), mode: ThemeMode.dark);
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/n3_note_editor_dark.png'));
    });
    testWidgets('history', (t) => sprintTab(t, 's5_history', 'HISTORY'));
    testWidgets('insights', (t) => sprintTab(t, 's7_insights', 'INSIGHTS'));
    testWidgets('goals', (t) => sprintTab(t, 'g1_goals', 'GOALS'));
    testWidgets('achievements', (t) => sprintTab(t, 'g3_achievements', 'ACHIEVEMENTS'));
    testWidgets('goal detail', (t) async {
      await sprintTab(t, 'g2_goal_detail', 'GOALS');
      await t.tap(find.text('Get AWS Solutions Architect certified'));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/g2_goal_detail.png'));
    });
    testWidgets('review summary', (t) async {
      await sprintTab(t, 'g4_review_summary', 'ACHIEVEMENTS');
      await t.tap(find.byTooltip('Share for review'));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/g4_review_summary.png'));
    });
    testWidgets('attendance', (t) async {
      await sprintTab(t, 'g5_attendance', 'INSIGHTS');
      await t.drag(find.text('Daily progress'), const Offset(0, -1250));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/g5_attendance.png'));
    });
    testWidgets('leave sheet', (t) async {
      await sprintTab(t, 'g6_leave_sheet', 'TODAY');
      await t.tap(find.text('Mark today as leave'));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/g6_leave_sheet.png'));
    });
    testWidgets('insights 30 dark', (t) => sprintTab(t, 's8_insights_30_dark', 'INSIGHTS', mode: ThemeMode.dark, thirty: true));
    testWidgets('insights scrolled', (t) async {
      await sprintTab(t, 's9_insights_lower', 'INSIGHTS');
      await t.drag(find.byType(ListView).last, const Offset(0, -700));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/s9_insights_lower.png'));
    });
    testWidgets('sprint settings', (t) => shot(t, 's6_sprint_settings', const SprintSettingsScreen()));
  });
  testWidgets('home dark', (t) => shot(t, '2_home_dark', const HomeScreen(), mode: ThemeMode.dark));
  testWidgets('home empty', (t) => shot(t, '3_home_empty', const HomeScreen(), empty: true));
  testWidgets('new water', (t) => shot(t, '4_new_water', EditScreen(template: templates[1])));
  testWidgets('edit weekly', (t) async {
    await shot(t, '5_edit_weekly', EditScreen(reminder: Reminder.fromJson(sampleReminders[3])));
  });
  testWidgets('sounds', (t) => shot(t, '6_sounds', const SoundPickerScreen(selectedUri: 'remindly-tune://soft_bells')));
  testWidgets('settings', (t) => shot(t, '7_settings', const SettingsScreen()));
  testWidgets('reminder settings', (t) => shot(t, '7b_reminder_settings', const ReminderSettingsScreen()));
  testWidgets('only daily sprint on', (t) async {
    sprintOn = true;
    settings['remindersOn'] = false;
    await shot(t, '7c_sprint_only', const Shell());
    settings.remove('remindersOn');
    sprintOn = false;
  });
  testWidgets('history', (t) => shot(t, '8_history', const HistoryScreen()));
  testWidgets('new blank', (t) => shot(t, '9_new_blank', const EditScreen()));
  testWidgets('repeat sheet', (t) async {
    await shot(t, '10_repeat_sheet', EditScreen(reminder: Reminder.fromJson(sampleReminders[3])));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/5_edit_weekly.png'));
    await t.tap(find.text('Repeat'));
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/10_repeat_sheet.png'));
  });
  testWidgets('long press', (t) async {
    await shot(t, '11_long_press', const HomeScreen());
    await t.longPress(find.text('Morning walk'));
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/11_long_press.png'));
  });
}
