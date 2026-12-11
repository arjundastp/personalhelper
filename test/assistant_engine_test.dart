import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remindly/assistant/assistant_state.dart';
import 'package:remindly/health/health_state.dart';
import 'package:remindly/sprint/notes_state.dart';
import 'package:remindly/sprint/sprint_state.dart';
import 'package:remindly/state.dart';

/// A fake phone: keeps what the app saves, and records Clock / AI calls.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 4, 10, 15); // Friday
  var sprint = <String, dynamic>{};
  var notes = '[]';
  var reminders = <Map<String, dynamic>>[];
  final calls = <String>[];
  var aiStatus = 'unavailable';
  var aiReply = '';
  var nextId = 1;
  var health = <String, dynamic>{};

  setUp(() {
    sprint = {'enabled': true, 'workdays': [1, 2, 3, 4, 5, 6], 'tasks': [], 'nextId': 100};
    notes = '[]';
    reminders = [];
    calls.clear();
    health = {'enabled': true};
    aiStatus = 'unavailable';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remindly/native'), (call) async {
      switch (call.method) {
        case 'getSprint':
          return jsonEncode(sprint);
        case 'saveSprint':
          sprint = jsonDecode(call.arguments as String) as Map<String, dynamic>;
          return null;
        case 'notesGet':
          return notes;
        case 'notesSave':
          notes = call.arguments as String;
          return null;
        case 'getReminders':
          return jsonEncode(reminders);
        case 'saveReminder':
          final r = jsonDecode(call.arguments as String) as Map<String, dynamic>;
          r['id'] = nextId++;
          reminders.add(r);
          return jsonEncode(r);
        case 'deleteReminder':
          reminders.removeWhere((r) => r['id'] == call.arguments);
          return null;
        case 'getSettings':
          return '{}';
        case 'getHistory':
          return '[]';
        case 'permissions':
          return '{}';
        case 'getTeam':
          return '{}';
        case 'getHealth':
          return jsonEncode(health);
        case 'saveHealth':
          health = jsonDecode(call.arguments as String) as Map<String, dynamic>;
          return null;
        case 'aiStatus':
          return aiStatus;
        case 'aiGenerate':
          calls.add('ai');
          return jsonEncode({'ok': true, 'text': aiReply});
        case 'setAlarm':
        case 'setTimer':
          calls.add('${call.method} ${jsonEncode(call.arguments)}');
          return true;
      }
      return null;
    });
  });

  Future<AssistantState> fresh() async {
    final a = AssistantState.instance..ai = 'unknown';
    a.now = () => now;
    SprintState.instance.now = () => now;
    await SprintState.instance.load();
    await NotesState.instance.load();
    await AppState.instance.refresh();
    HealthState.instance.now = () => now;
    return a;
  }

  test('add a task, see it in "what\'s on today", complete it, undo', () async {
    final a = await fresh();
    var r = await a.handle('add review the PR to today');
    expect(r.done, 'Task added');
    expect(SprintState.instance.tasksFor('2026-12-04').single.text, 'Review the PR');
    r = await a.handle("what's on today?");
    expect(r.text, contains('Review the PR'));
    r = await a.handle('mark the PR review done');
    expect(r.done, 'Task done');
    expect(SprintState.instance.tasksFor('2026-12-04').single.status, TaskStatus.done);
    await r.undo!();
    expect(SprintState.instance.tasksFor('2026-12-04').single.status, TaskStatus.open);
  });

  test('note and its undo', () async {
    final a = await fresh();
    final r = await a.handle('note: ask IT about the laptop');
    expect(NotesState.instance.notes.single.text, 'Ask IT about the laptop');
    await r.undo!();
    expect(NotesState.instance.notes, isEmpty);
  });

  test('reminder is saved like the editor would, and can be undone', () async {
    final a = await fresh();
    final r = await a.handle('remind me to call Mom at 6 pm');
    expect(r.text, contains('today at 6:00 PM'));
    expect(reminders.single['title'], 'Call Mom');
    expect(reminders.single['hour'], 18);
    await r.undo!();
    expect(reminders, isEmpty);
  });

  test('alarm and timer go to the Clock app', () async {
    final a = await fresh();
    await a.handle('set an alarm for 6:30 am');
    await a.handle('set a timer for 10 minutes');
    expect(calls, ['setAlarm {"hour":6,"minute":30,"label":""}', 'setTimer {"seconds":600,"label":""}']);
  });

  test('without on-device AI, unknown requests get a helpful answer and no model call', () async {
    final a = await fresh();
    final r = await a.handle('write me a poem');
    expect(r.text, contains('did not understand'));
    expect(calls, isEmpty);
  });

  test('with on-device AI: a command it returns is still carried out by DayMate\'s own rules', () async {
    final a = await fresh();
    aiStatus = 'available';
    aiReply = 'CMD: set a timer for 5 minutes';
    final r = await a.handle('I need to boil an egg');
    expect(calls, ['ai', 'setTimer {"seconds":300,"label":""}']);
    expect(r.viaAi, isTrue);
    expect(r.done, 'Timer started');
  });

  test('with on-device AI: answers are shown; nonsense commands are not executed', () async {
    final a = await fresh();
    aiStatus = 'available';
    aiReply = 'ANSWER: You have no tasks yet today.';
    expect((await a.handle('am I busy?')).text, 'You have no tasks yet today.');
    aiReply = 'CMD: delete all my reminders';
    final r = await a.handle('clean up everything');
    expect(calls.where((c) => c != 'ai'), isEmpty, reason: 'only the allowed commands can act');
    expect(r.text, isNot(contains('delete')));
  });

  test('blood pressure by voice: logged, answered, undone; odd readings refused', () async {
    final a = await fresh();
    final r = await a.handle('BP 128 over 84 pulse 72');
    expect(r.done, 'Reading saved');
    expect(r.text, contains('High · stage 1'));
    expect(HealthState.instance.latest!.slot, 'morning');
    expect((await a.handle("what's my blood pressure")).text, contains('128/84'));
    await r.undo!();
    expect(HealthState.instance.readings, isEmpty);
    expect((await a.handle('bp 80 over 120')).text, isNot(contains('Logged')));
  });
}
