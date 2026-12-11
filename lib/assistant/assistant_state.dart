import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../health/bp.dart';
import '../health/health_state.dart';
import '../models.dart';
import '../native.dart';
import '../sprint/notes_state.dart';
import '../sprint/sprint_state.dart';
import '../state.dart';
import '../team/team_state.dart';
import '../team/timesheet.dart';
import 'commands.dart';

class AssistantMessage {
  final bool fromUser;
  final String text;
  final String? done; // short label of what was done, e.g. "Reminder added"
  Future<void> Function()? undo;
  final bool viaAi; // answered or understood with the on-device model
  AssistantMessage.user(this.text) : fromUser = true, done = null, viaAi = false;
  AssistantMessage.reply(this.text, {this.done, this.undo, this.viaAi = false}) : fromUser = false;
}

/// The DayMate assistant: understands a request (rules first, the on-device model second),
/// acts only through the commands in commands.dart, and answers from your DayMate data.
/// Nothing leaves the phone. The conversation is kept only while the app is open.
class AssistantState extends ChangeNotifier {
  AssistantState._();
  static final AssistantState instance = AssistantState._();

  final messages = <AssistantMessage>[];
  bool busy = false;
  bool listening = false;
  String ai = 'unknown'; // available | downloadable | downloading | unavailable | unknown

  DateTime Function() now = DateTime.now;

  AppState get _app => AppState.instance;
  SprintState get _sprint => SprintState.instance;
  TeamState get _team => TeamState.instance;
  NotesState get _notes => NotesState.instance;
  HealthState get _health => HealthState.instance;

  Future<void> refreshAi() async {
    try {
      ai = await Native.aiStatus();
    } catch (_) {
      ai = 'unavailable';
    }
    notifyListeners();
  }

  Future<void> downloadAi() async {
    ai = 'downloading';
    notifyListeners();
    try {
      await Native.aiDownload();
    } catch (_) {}
  }

  void clear() {
    messages.clear();
    notifyListeners();
  }

  /// Voice input; the answer is spoken too.
  Future<void> listen() async {
    if (listening || busy) return;
    listening = true;
    notifyListeners();
    String? text;
    try {
      text = await Native.listen();
    } catch (e) {
      messages.add(AssistantMessage.reply('Voice input is not available on this phone. You can type instead.'));
    }
    listening = false;
    notifyListeners();
    if (text != null && text.trim().isNotEmpty) await send(text, voice: true);
  }

  Future<void> send(String input, {bool voice = false}) async {
    final text = input.trim();
    if (text.isEmpty || busy) return;
    messages.add(AssistantMessage.user(text));
    busy = true;
    notifyListeners();
    AssistantMessage reply;
    try {
      reply = await handle(text);
    } catch (e) {
      reply = AssistantMessage.reply('Sorry, that did not work: $e');
    }
    messages.add(reply);
    busy = false;
    notifyListeners();
    if (voice) {
      try {
        await Native.speak(reply.text);
      } catch (_) {}
    }
  }

  /// Understands and carries out one request.
  Future<AssistantMessage> handle(String text) async {
    final t = now();
    final cmd = parse(text, t);
    if (cmd is! Unknown) return run(cmd, text);
    if (ai != 'available') await refreshAi();
    if (ai == 'available') return _askModel(text);
    return AssistantMessage.reply(
      ai == 'downloadable' || ai == 'downloading'
          ? 'I did not understand that. Free-form questions need the on-device AI, which is not downloaded yet (see the top of this screen). Meanwhile try: "what\'s on today", "remind me to … at 6", "set a timer for 10 minutes".'
          : 'I did not understand that. Try: "what\'s on today", "remind me to … at 6 pm", "add … to today", "set an alarm for 6:30 am", "how many hours do I need".',
    );
  }

  // ---------------------------------------------------------------- the on-device model

  Future<AssistantMessage> _askModel(String text) async {
    final t = now();
    final prompt =
        '''
You are DayMate, a phone assistant. Now: ${DateFormat('EEEE d MMMM y, h:mm a').format(t)}.
If the user wants an action, reply with ONE line "CMD: " followed by one of:
remind me to <what> at <h:mm am/pm> [today|tomorrow|on <weekday>]
remind me in <n> minutes to <what>
add <task> to today|tomorrow
mark <task> done
note <text>
set an alarm for <h:mm am/pm>
set a timer for <n> minutes
mark today|tomorrow as leave|half day
bp <systolic> over <diastolic> pulse <n>
Otherwise reply "ANSWER: " and at most 3 short sentences, using ONLY the data below. If the data does not say, say you don't know.
DATA:
${context()}
USER: $text''';
    final out = (await Native.aiGenerate(prompt)).trim();
    final line = out.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '').trim();
    if (line.toUpperCase().startsWith('CMD:')) {
      final c = parse(line.substring(4).trim(), t);
      if (c is! Unknown && c is! Ask) {
        final r = await run(c, text);
        return AssistantMessage.reply(r.text, done: r.done, undo: r.undo, viaAi: true);
      }
      if (c is Ask) return run(c, text);
    }
    var answer = out.replaceFirst(RegExp(r'^\s*ANSWER:\s*', caseSensitive: false), '').trim();
    if (answer.isEmpty || answer.toUpperCase().startsWith('CMD:')) answer = 'Sorry, I could not work that out. Try asking in a different way.';
    return AssistantMessage.reply(answer, viaAi: true);
  }

  /// A compact picture of your DayMate data for the on-device model (it has a small memory).
  String context() {
    final t = now();
    final b = StringBuffer();
    final today = isoDate(t), tomorrow = isoDate(t.add(const Duration(days: 1)));
    if (_sprint.enabled) {
      String line(SprintTask x) => '- ${x.text} [${x.status == TaskStatus.open ? 'to do' : x.status}]${x.note == null ? '' : ' (note: ${x.note})'}';
      b.writeln('Tasks today:');
      for (final x in _sprint.tasksFor(today).take(12)) {
        b.writeln(line(x));
      }
      final tm = _sprint.tasksFor(tomorrow);
      if (tm.isNotEmpty) {
        b.writeln('Tasks tomorrow:');
        for (final x in tm.take(8)) {
          b.writeln(line(x));
        }
      }
      final leave = _sprint.leaveOn(today);
      if (leave != null) b.writeln('Today: ${leave.label}');
      for (final g in _sprint.goals.where((g) => g.status == GoalStatus.active).take(5)) {
        b.writeln('Goal: ${g.title} ${g.progress}%${g.targetDate == null ? '' : ' (target ${g.targetDate})'}');
      }
    }
    if (_app.remindersOn) {
      b.writeln('Next reminders:');
      for (final r in _app.upcoming.take(5)) {
        b.writeln('- ${r.title} at ${DateFormat('EEE h:mm a').format(r.nextAlert!)}');
      }
    }
    if (_team.enabled && _team.summaries.isNotEmpty) {
      final s = _team.summaries.first;
      b.writeln('Teams/email summary for ${s.date}:');
      for (final h in s.highlights.take(5)) {
        b.writeln('- $h');
      }
      for (final a in s.actions.take(6)) {
        b.writeln('- For me: ${a.text} (${a.source})');
      }
      final ts = _team.latestTimesheet;
      if (ts != null) b.writeln('Hours: ${_hoursLine(computeHours(ts, t))}');
    }
    if (_health.enabled && _health.latest != null) {
      final l = _health.latest!;
      final s7 = _health.stats(7);
      b.writeln('Blood pressure: latest ${l.sys}/${l.dia} pulse ${l.pulse} (${l.category.label}) on ${DateFormat('EEE d MMM h:mm a').format(l.at)}; '
          '7-day morning avg ${s7.morning.text}, night avg ${s7.night.text}.');
    }
    final notes = _notes.sorted.where((n) => !n.isEmpty).take(4);
    for (final n in notes) {
      final body = n.text.replaceAll('\n', ' ');
      b.writeln('Note (${n.date}): ${n.title.isEmpty ? '' : '${n.title}: '}${body.length > 100 ? body.substring(0, 100) : body}');
    }
    final s = b.toString();
    return s.length > 3000 ? s.substring(0, 3000) : s;
  }

  // ---------------------------------------------------------------- commands

  String _time(DateTime d) {
    final day = isoDate(d) == isoDate(now())
        ? 'today'
        : isoDate(d) == isoDate(now().add(const Duration(days: 1)))
        ? 'tomorrow'
        : DateFormat('EEEE d MMM').format(d);
    return '$day at ${DateFormat('h:mm a').format(d)}';
  }

  Future<AssistantMessage> run(Command c, String original) async {
    switch (c) {
      case CreateReminder(:final title, :final at):
        if (!_app.remindersOn) return AssistantMessage.reply('Reminders is turned off. Turn it on in General settings first.');
        final saved = await _app.save(
          Reminder(
            title: title,
            startDate: dateOnly(at),
            hour: at.hour,
            minute: at.minute,
            soundUri: _app.setting<String?>('defaultSoundUri', null),
            soundName: _app.setting<String?>('defaultSoundName', null),
            vibrate: _app.setting('vibrate', true),
            snoozeMinutes: (_app.settings['snoozeMinutes'] as num?)?.toInt() ?? 10,
          ),
        );
        return AssistantMessage.reply(
          'OK, I\'ll remind you to ${title[0].toLowerCase()}${title.substring(1)} ${_time(at)}.',
          done: 'Reminder added',
          undo: () => _app.delete(saved.id),
        );

      case AddTask(:final text, :final date):
        if (!_sprint.enabled) return AssistantMessage.reply('Daily Sprint is turned off. Turn it on in General settings first.');
        final key = isoDate(date);
        await _sprint.add(key, text);
        final added = _sprint.tasksFor(key).where((x) => x.text == text).fold<SprintTask?>(null, (m, x) => m == null || x.id > m.id ? x : m);
        final day = key == _sprint.today ? 'today\'s' : '${DateFormat('EEEE').format(date)}\'s';
        return AssistantMessage.reply('Added "$text" to $day tasks.', done: 'Task added', undo: added == null ? null : () => _sprint.delete(added.id));

      case CompleteTask(:final query):
        if (!_sprint.enabled) return AssistantMessage.reply('Daily Sprint is turned off.');
        final task = _bestTask(query);
        if (task == null) return AssistantMessage.reply('I could not find an open task like "$query" today. Say "what\'s on today" to see them.');
        await _sprint.toggleDone(task.id);
        return AssistantMessage.reply('Marked "${task.text}" as done. Nice!', done: 'Task done', undo: () => _sprint.toggleDone(task.id));

      case AddNote(:final text):
        final n = _notes.create(date: isoDate(now()))..text = text;
        await _notes.save(n, ink: [[]]);
        return AssistantMessage.reply('Saved a note: "$text"', done: 'Note saved', undo: () => _notes.delete(n.id));

      case SetAlarm(:final hour, :final minute, :final label, when: final at):
        final ok = await Native.setAlarm(hour, minute, label);
        return AssistantMessage.reply(
          ok ? 'Alarm set in your Clock app for ${_time(at)}${label.isEmpty ? '' : ' ($label)'}.' : 'Your phone\'s Clock app did not accept the alarm.',
          done: ok ? 'Alarm set' : null,
        );

      case SetTimer(:final seconds, :final label):
        final ok = await Native.setTimer(seconds, label);
        return AssistantMessage.reply(
          ok ? 'Timer started for ${_duration(seconds)}${label.isEmpty ? '' : ' ($label)'}.' : 'Your phone\'s Clock app did not accept the timer.',
          done: ok ? 'Timer started' : null,
        );

      case MarkLeave(:final date, :final type):
        if (!_sprint.enabled) return AssistantMessage.reply('Daily Sprint is turned off, so leave days are not tracked.');
        final key = isoDate(date);
        final before = _sprint.leaveOn(key);
        final moved = await _sprint.setLeave(key, type == 'half' ? LeaveType.half : (type == 'holiday' ? LeaveType.holiday : LeaveType.leave));
        final what = type == 'half' ? 'a half day' : (type == 'holiday' ? 'a holiday' : 'leave');
        final day = key == _sprint.today ? 'Today' : DateFormat('EEEE d MMM').format(date);
        return AssistantMessage.reply(
          '$day is marked as $what.${moved > 0 ? ' $moved open task${moved == 1 ? ' was' : 's were'} moved to the next work day.' : ''}',
          done: 'Leave marked',
          undo: before == null && moved == 0 ? () => _sprint.clearLeave(key) : null,
        );

      case LogBp(:final sys, :final dia, :final pulse):
        if (!_health.enabled) return AssistantMessage.reply('Health is turned off. Turn it on in General settings to log blood pressure.');
        final problem = checkReading(sys, dia, pulse == 0 ? null : pulse);
        if (problem != null) return AssistantMessage.reply('That reading looks off: $problem');
        final r = await _health.add(sys: sys, dia: dia, pulse: pulse, at: now());
        return AssistantMessage.reply(
          'Logged ${BpSlot.label(r.slot).toLowerCase()} blood pressure $sys/$dia${pulse > 0 ? ', pulse $pulse' : ''}. That is in the "${r.category.label}" range.',
          done: 'Reading saved',
          undo: () => _health.delete(r.id),
        );

      case Ask(:final topic):
        return AssistantMessage.reply(answer(topic, original));

      case Unknown():
        return AssistantMessage.reply('I did not understand that.');
    }
  }

  SprintTask? _bestTask(String query) {
    final words = query.toLowerCase().split(RegExp(r'\W+')).where((w) => w.length > 1).toSet();
    SprintTask? best;
    var bestScore = 0.0;
    final today = _sprint.today;
    final candidates = _sprint.tasks.where((x) => x.status == TaskStatus.open && x.date.compareTo(today) <= 0).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    for (final x in candidates) {
      final tw = x.text.toLowerCase().split(RegExp(r'\W+')).where((w) => w.length > 1).toSet();
      if (tw.isEmpty) continue;
      final hit = words.where((w) => tw.any((t) => t == w || t.startsWith(w) || w.startsWith(t))).length;
      final score = hit / words.length + (x.date == today ? 0.01 : 0);
      if (score > bestScore) {
        bestScore = score;
        best = x;
      }
    }
    return bestScore >= 0.5 ? best : null;
  }

  static String _duration(int s) {
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    return [if (h > 0) '$h hour${h == 1 ? '' : 's'}', if (m > 0) '$m minute${m == 1 ? '' : 's'}', if (sec > 0) '$sec second${sec == 1 ? '' : 's'}'].join(' ');
  }

  String _hoursLine(HoursStatus s) {
    String h(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    final month = DateFormat('MMMM').format(DateTime(s.year, s.month));
    if (s.targetMet) return '${h(s.total)} h for $month: the 160 h target is reached.';
    if (s.minMet) return '${h(s.total)} h for $month: the 150 h minimum is reached; ${h(s.needFor(targetHours))} h more for 160.';
    final per = s.perDayFor(minHours);
    return '${h(s.total)} h of 150 for $month. You need ${h(s.needFor(minHours))} h more'
        '${per == null ? ', and no working days are left' : ' in ${s.workdaysLeft + (s.todayOpen ? 1 : 0)} working days, about ${per.toStringAsFixed(1)} h a day'}'
        ' (salary on ${DateFormat('d MMM').format(s.salary)}).';
  }

  /// Answers a question from your DayMate data, without the model.
  String answer(Topic topic, String original) {
    final t = now();
    switch (topic) {
      case Topic.today:
      case Topic.tomorrow:
        final day = topic == Topic.today ? t : t.add(const Duration(days: 1));
        final key = isoDate(day);
        final word = topic == Topic.today ? 'today' : 'tomorrow';
        final parts = <String>[];
        if (_sprint.enabled) {
          final leave = _sprint.leaveOn(key);
          if (leave != null) parts.add('You are on ${leave.label.toLowerCase()} $word.');
          final list = _sprint.tasksFor(key);
          if (list.isEmpty) {
            parts.add('No tasks planned for $word.');
          } else {
            final open = list.where((x) => x.status == TaskStatus.open).toList();
            final done = list.where((x) => x.status == TaskStatus.done).length;
            parts.add(
              topic == Topic.today
                  ? '$done of ${list.length} tasks done.${open.isEmpty ? ' Everything is done!' : ' Still to do: ${open.map((x) => x.text).join('; ')}.'}'
                  : 'Planned: ${list.map((x) => x.text).join('; ')}.',
            );
          }
        }
        if (_app.remindersOn) {
          final rems = _app.upcoming.where((r) => isoDate(r.nextAlert!) == key && r.nextAlert!.isAfter(t)).toList();
          if (rems.isNotEmpty) {
            parts.add('Reminders: ${rems.take(4).map((r) => '${r.title} at ${DateFormat('h:mm a').format(r.nextAlert!)}').join('; ')}.');
          }
        }
        return parts.isEmpty ? 'Nothing planned for $word.' : parts.join(' ');

      case Topic.reminders:
        if (!_app.remindersOn) return 'Reminders is turned off.';
        final next = _app.upcoming.where((r) => r.nextAlert!.isAfter(t)).take(4).toList();
        if (next.isEmpty) return 'No reminders coming up.';
        return 'Next: ${next.map((r) => '${r.title}, ${_time(r.nextAlert!)}').join('; ')}.';

      case Topic.hours:
        if (!_team.enabled) return 'Working hours come with the Teams summary. Turn on Teams in General settings.';
        final ts = _team.latestTimesheet;
        if (ts == null) return 'No timesheet data yet. It appears once your Claude routine adds the ERP timesheet.';
        return _hoursLine(computeHours(ts, t));

      case Topic.teams:
        if (!_team.enabled || _team.summaries.isEmpty) return 'No Teams summary yet.';
        final s = _team.summaries.first;
        final when = s.date == isoDate(t.subtract(const Duration(days: 1))) ? 'yesterday' : DateFormat('EEE d MMM').format(DateTime.parse(s.date));
        // "What did Ravi ask …": keep the items that mention a word from the question.
        const stop = {
          'what',
          'did',
          'ask',
          'asked',
          'me',
          'my',
          'the',
          'any',
          'anything',
          'about',
          'from',
          'teams',
          'email',
          'mail',
          'yesterday',
          'today',
          'need',
          'needs',
          'attention',
          'for',
          'is',
          'are',
          'there',
          'items',
          'action',
          'pending',
          'messages',
          'chats',
          'with',
          'tell',
        };
        final words = original.toLowerCase().split(RegExp(r"[^a-z0-9]+")).where((w) => w.length > 2 && !stop.contains(w)).toList();
        var actions = [...s.actions]..sort((a, b) => (b.text.toLowerCase().contains('pulse') ? 1 : 0) - (a.text.toLowerCase().contains('pulse') ? 1 : 0));
        var highlights = s.highlights;
        if (words.isNotEmpty) {
          bool hit(String x) => words.any((w) => x.toLowerCase().contains(w));
          final a2 = actions.where((a) => hit('${a.text} ${a.source}')).toList();
          final h2 = highlights.where(hit).toList();
          if (a2.isNotEmpty || h2.isNotEmpty) {
            actions = a2;
            highlights = h2;
          } else if (words.any((w) => w != 'pulse')) {
            return 'Nothing about "${words.join(' ')}" in the summary for $when.';
          }
        }
        final parts = <String>[];
        if (actions.isNotEmpty) parts.add('For you ($when): ${actions.take(3).map((a) => '${a.text} (${a.source})').join('; ')}.');
        if (highlights.isNotEmpty) parts.add('Highlights: ${highlights.take(2).join(' ')}');
        return parts.isEmpty ? 'Nothing needs you from $when.' : parts.join(' ');

      case Topic.goals:
        if (!_sprint.enabled) return 'Goals are part of Daily Sprint, which is turned off.';
        final goals = _sprint.goals.where((g) => g.status == GoalStatus.active).toList();
        if (goals.isEmpty) return 'No active goals.';
        return goals.take(4).map((g) => '${g.title}: ${g.progress}%').join('; ');

      case Topic.notes:
        final list = _notes.sorted.where((n) => !n.isEmpty).take(3).toList();
        if (list.isEmpty) return 'No notes yet. Say "note …" to add one.';
        return 'Latest notes: ${list.map((n) => n.title.isNotEmpty ? n.title : n.text.split('\n').first).join('; ')}.';

      case Topic.bp:
        if (!_health.enabled) return 'Health is turned off. Turn it on in General settings to track blood pressure.';
        final last = _health.latest;
        if (last == null) return 'No blood pressure readings yet. Say "BP 120 over 80 pulse 72" to log one.';
        final s = _health.stats(7);
        final avg = s.all.count == 0
            ? ''
            : ' Last 7 days: morning ${s.morning.text}, night ${s.night.text}${s.all.pulse > 0 ? ', pulse ${s.all.pulse.round()}' : ''}.';
        return 'Latest: ${last.sys}/${last.dia}${last.pulse > 0 ? ', pulse ${last.pulse}' : ''} (${last.category.label}), ${_time(last.at)}.$avg';

      case Topic.help:
        return 'I can answer from your DayMate data and do simple things. Try: "what\'s on today", "remind me to call Mom at 6 pm", '
            '"add review PR to today", "mark the slides task done", "note: …", "set an alarm for 6:30 am", "set a timer for 10 minutes", '
            '"how many hours do I need", "what did Ravi ask me", "BP 128 over 84 pulse 72".';
    }
  }
}
