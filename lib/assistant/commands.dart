/// DayMate assistant: turns what you say or type into a command. Plain rules, no AI, fully on the
/// phone. Anything these rules don't understand may be rewritten by the on-device model into one
/// of these sentence forms and parsed again, so actions always go through this one place.
library;

sealed class Command {
  const Command();
}

/// "Remind me to call Mom at 6 pm", "remind me in 20 minutes to stretch".
class CreateReminder extends Command {
  final String title;
  final DateTime at;
  const CreateReminder(this.title, this.at);
}

/// "Add review PR to today", "add task book tickets tomorrow".
class AddTask extends Command {
  final String text;
  final DateTime date;
  const AddTask(this.text, this.date);
}

/// "Mark the slides task done", "I finished the weekly report".
class CompleteTask extends Command {
  final String query;
  const CompleteTask(this.query);
}

/// "Note: ask IT about the laptop", "take a note that the demo moved to Friday".
class AddNote extends Command {
  final String text;
  const AddNote(this.text);
}

/// "Set an alarm for 6:30 am", "wake me up at 6".
class SetAlarm extends Command {
  final int hour, minute;
  final String label;
  final DateTime when; // for the reply ("tomorrow at 6:00 AM")
  const SetAlarm(this.hour, this.minute, this.label, this.when);
}

/// "Set a timer for 10 minutes", "5 minute timer for tea".
class SetTimer extends Command {
  final int seconds;
  final String label;
  const SetTimer(this.seconds, this.label);
}

/// "Mark tomorrow as leave", "half day today".
class MarkLeave extends Command {
  final DateTime date;
  final String type; // leave | half | holiday
  const MarkLeave(this.date, this.type);
}

/// "BP 128 over 84 pulse 72", "log blood pressure 130/85, heart rate 70".
class LogBp extends Command {
  final int sys, dia, pulse; // pulse 0 = not given
  const LogBp(this.sys, this.dia, this.pulse);
}

enum Topic { today, tomorrow, reminders, hours, teams, goals, notes, bp, help }

/// A question answered from your DayMate data.
class Ask extends Command {
  final Topic topic;
  const Ask(this.topic);
}

class Unknown extends Command {
  final String text;
  const Unknown(this.text);
}

String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Removes polite openers and trailing punctuation: "Hey DayMate, can you please …?" -> "…".
String normalise(String input) {
  var s = _clean(input.toLowerCase().replaceAll('’', "'"));
  s = s.replaceAll(RegExp(r'[.!?]+$'), '');
  final openers = RegExp(
    r"^(hey |hi |ok |okay )?(daymate[, ]*)?((can|could|would|will) you |please |kindly |i want to |i'd like to |i need to |i want you to )*",
  );
  s = s.replaceFirst(openers, '');
  s = s.replaceFirst(RegExp(r'^please '), '');
  return _clean(s);
}

const _weekdays = {'monday': 1, 'tuesday': 2, 'wednesday': 3, 'thursday': 4, 'friday': 5, 'saturday': 6, 'sunday': 7};
const _numbers = {
  'a': 1,
  'an': 1,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'fifteen': 15,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'forty five': 45,
  'half an': 30,
  'half': 30,
};

int? _num(String s) => int.tryParse(s) ?? _numbers[s];

/// Time words found in a sentence, and the sentence without them.
class _When {
  DateTime? day; // explicit day (today/tomorrow/weekday)
  int? hour, minute; // explicit clock time
  bool? pm; // am/pm given
  Duration? after; // "in 20 minutes"
  String rest = '';
}

_When _extractWhen(String s, DateTime now) {
  final w = _When();
  var t = ' $s ';
  DateTime d0(DateTime d) => DateTime(d.year, d.month, d.day);

  final rel = RegExp(
    r' (in|after) (\d+|an?|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|forty five|forty|half an) (min|mins|minute|minutes|hr|hrs|hour|hours)\b',
  );
  final m = rel.firstMatch(t);
  if (m != null) {
    final n = _num(m.group(2)!) ?? 1;
    final unit = m.group(3)!;
    final half = m.group(2) == 'half an';
    w.after = unit.startsWith('h') ? (half ? const Duration(minutes: 30) : Duration(hours: n)) : Duration(minutes: n);
    t = t.replaceFirst(m.group(0)!, ' ');
  }

  if (t.contains(' day after tomorrow ')) {
    w.day = d0(now).add(const Duration(days: 2));
    t = t.replaceFirst(' day after tomorrow ', ' ');
  } else if (RegExp(r' tomorrow\b').hasMatch(t)) {
    w.day = d0(now).add(const Duration(days: 1));
    t = t.replaceFirst(RegExp(r' tomorrow\b'), ' ');
  } else if (RegExp(r' (today|tonight|this evening|this afternoon|this morning)\b').hasMatch(t)) {
    final mm = RegExp(r' (today|tonight|this evening|this afternoon|this morning)\b').firstMatch(t)!;
    w.day = d0(now);
    if (mm.group(1) == 'tonight' || mm.group(1) == 'this evening' || mm.group(1) == 'this afternoon') w.pm = true;
    if (mm.group(1) == 'this morning') w.pm = false;
    t = t.replaceFirst(mm.group(0)!, ' ');
  } else {
    final wd = RegExp(r' (on |next |this )?(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b').firstMatch(t);
    if (wd != null) {
      final target = _weekdays[wd.group(2)]!;
      var add = (target - now.weekday) % 7;
      if (add == 0) add = 7;
      w.day = d0(now).add(Duration(days: add));
      t = t.replaceFirst(wd.group(0)!, ' ');
    }
  }

  final clock = RegExp(r' (at |by |for |around )?(\d{1,2})(?:[:.](\d{2}))? ?(am|pm|a\.m\.|p\.m\.|o.?clock)?( in the (morning|afternoon|evening|night))?\b');
  for (final c in clock.allMatches(t)) {
    final hasAt = c.group(1) != null;
    final hasMin = c.group(3) != null;
    final ampm = c.group(4);
    final part = c.group(6);
    if (!hasAt && !hasMin && ampm == null && part == null) continue; // a bare number is not a time ("add 2 tasks")
    final h = int.parse(c.group(2)!);
    final mi = int.tryParse(c.group(3) ?? '0') ?? 0;
    if (h > 23 || mi > 59) continue;
    w.hour = h;
    w.minute = mi;
    if (ampm != null && ampm.startsWith('p')) w.pm = true;
    if (ampm != null && ampm.startsWith('a')) w.pm = false;
    if (part == 'morning') w.pm = false;
    if (part == 'afternoon' || part == 'evening' || part == 'night') w.pm = true;
    t = t.replaceFirst(c.group(0)!, ' ');
    break;
  }
  if (w.hour == null) {
    final words = RegExp(r' (in the )?(morning|noon|afternoon|evening|night)\b').firstMatch(t);
    if (words != null) {
      w.hour = switch (words.group(2)) {
        'morning' => 9,
        'noon' => 12,
        'afternoon' => 15,
        'evening' => 18,
        _ => 21,
      };
      w.minute = 0;
      w.pm = null;
      t = t.replaceFirst(words.group(0)!, ' ');
    }
  }
  w.rest = _clean(t);
  return w;
}

/// The moment described by [w], or null when it names no time at all.
DateTime? _resolve(_When w, DateTime now, {bool needTime = false}) {
  if (w.after != null) return now.add(w.after!);
  if (w.hour == null) {
    if (needTime || w.day == null) return null;
    return DateTime(w.day!.year, w.day!.month, w.day!.day, 9); // a day without a time: 9 AM
  }
  var h = w.hour!;
  if (w.pm == true && h < 12) h += 12;
  if (w.pm == false && h == 12) h = 0;
  final day = w.day ?? DateTime(now.year, now.month, now.day);
  var at = DateTime(day.year, day.month, day.day, h, w.minute ?? 0);
  if (w.pm == null && w.hour! >= 1 && w.hour! <= 11) {
    // "at 6" with no am/pm: the next 6 o'clock still ahead (6 AM, else 6 PM, else tomorrow 6 AM).
    final pm = at.add(const Duration(hours: 12));
    if (!at.isAfter(now) && pm.isAfter(now)) at = pm;
  }
  if (w.day == null && !at.isAfter(now)) at = at.add(const Duration(days: 1));
  return at;
}

String _stripFillers(String s) =>
    _clean(_clean(s).replaceFirst(RegExp(r'^(to|about|that|of|for|:)\s+'), '').replaceFirst(RegExp(r'\s+(at|on|for|by|to)$'), ''));

/// Parses one request. [now] is the current time (injectable for tests).
Command parse(String input, DateTime now) {
  final s = normalise(input);
  if (s.isEmpty) return const Ask(Topic.help);
  final today = DateTime(now.year, now.month, now.day);

  // ---- blood pressure ----
  final bp =
      RegExp(
        r'^(?:log |add |record |save |my )?(?:bp|b\.p\.?|blood pressure)(?: is| was| reading| today)?:? (\d{2,3}) ?(?:/|over|by|and|,| ) ?(\d{2,3})(?:[ ,]+(?:mmhg)?)?(?:[ ,]*(?:and )?(?:pulse|heart rate|hr|bpm)(?: is| of| rate)?:? (\d{2,3}))?(?: bpm)?$',
      ).firstMatch(s) ??
      RegExp(r'^(\d{2,3}) ?(?:/|over) ?(\d{2,3})(?:[ ,]+(?:pulse|heart rate|hr)? ?(\d{2,3}))?(?: bpm)?$').firstMatch(s);
  if (bp != null) {
    final sys = int.parse(bp.group(1)!), dia = int.parse(bp.group(2)!);
    final pulse = int.tryParse(bp.group(3) ?? '') ?? 0;
    if (sys > dia) return LogBp(sys, dia, pulse);
  }

  // ---- timers ----
  final timer = RegExp(r'^(set |start |put )?(a |an )?(?:timer (?:for |of )?(.+?)|(.+?) timer)(?: (?:for|called|named) (.+))?$').firstMatch(s);
  if (timer != null) {
    final amount = timer.group(3) ?? timer.group(4) ?? '';
    final secs = _duration(amount);
    if (secs != null) return SetTimer(secs, _clean(timer.group(5) ?? ''));
  }

  // ---- alarms ----
  if (RegExp(r'^(set |create |add |put )?(an |a |my )?alarm\b|^wake me( up)?\b').hasMatch(s)) {
    var rest = s.replaceFirst(RegExp(r'^(set |create |add |put )?(an |a |my )?alarm|^wake me( up)?'), '');
    String label = '';
    final lab = RegExp(r' (?:for|called|named|labelled|labeled|to) ([a-z].*)$').firstMatch(' $rest');
    final w = _extractWhen(rest, now);
    if (lab != null && !RegExp(r'^\d').hasMatch(lab.group(1)!)) {
      final cut = ' ${w.rest}'.indexOf(RegExp(r' (?:for|called|named|labelled|labeled|to) [a-z]'));
      if (cut >= 0) label = _stripFillers(' ${w.rest}'.substring(cut));
    }
    final at = _resolve(w, now, needTime: true);
    if (at != null) return SetAlarm(at.hour, at.minute, label, at);
  }

  // ---- reminders ----
  final rem = RegExp(
    r'^(remind me|set (a |an )?reminder|add (a |an )?reminder|create (a |an )?reminder|new reminder|reminder)( (?:to|about|that|for)\b|:)?\s*(.*)$',
  ).firstMatch(s);
  if (rem != null) {
    final w = _extractWhen(' ${rem.group(6) ?? ''}', now);
    final at = _resolve(w, now);
    final title = _stripFillers(w.rest);
    if (at != null) return CreateReminder(_capital(title.isEmpty ? 'Reminder' : _orig(input, title)), at);
    return Unknown(input);
  }

  // ---- leave ----
  final leave = RegExp(
    r"^(mark |put |set |apply |add )?(me )?(on |as |for )?(a )?(half[- ]day|holiday|leave|day off)( leave)?( for| on)?( today| tomorrow| day after tomorrow)?( as (leave|half[- ]day|holiday))?$|^(i'm|i am|i will be|i'll be) (on leave|off|on (a )?half[- ]day)( today| tomorrow)$|^(mark )?(today|tomorrow) (as |is )?(a )?(leave|half[- ]day|holiday|day off)$",
  ).firstMatch(s);
  if (leave != null && RegExp(r'\b(leave|half[- ]day|holiday|off)\b').hasMatch(s) && !s.contains('how many')) {
    final day = s.contains('day after tomorrow')
        ? today.add(const Duration(days: 2))
        : s.contains('tomorrow')
        ? today.add(const Duration(days: 1))
        : today;
    final type = RegExp(r'half[- ]day').hasMatch(s) ? 'half' : (s.contains('holiday') ? 'holiday' : 'leave');
    return MarkLeave(day, type);
  }

  // ---- notes ----
  final note = RegExp(r'^(take a note|make a note|add a note|write down|jot down|note down|note)( that| to|:)?\s+(.+)$').firstMatch(s);
  if (note != null) return AddNote(_capital(_orig(input, note.group(3)!)));

  // ---- complete a task ----
  final done =
      RegExp(r'^(mark|tick( off)?|complete|finish|close|check( off)?)( the)? (.+?)( task)?( as)?( done| complete| completed| finished)?$').firstMatch(s) ??
      RegExp(r'^(i )?(finished|completed|did|done with)( the)? (.+?)( task)?$').firstMatch(s);
  if (done != null && !RegExp(r'\b(leave|holiday|half day)\b').hasMatch(s)) {
    final q = done.groupCount >= 5 && done.group(5) != null && s.startsWith(RegExp(r'(mark|tick|complete|finish|close|check)'))
        ? done.group(5)!
        : done.group(4) ?? '';
    final query = _clean(q.replaceFirst(RegExp(r'^(the |my )'), ''));
    if (query.isNotEmpty && query != 'it') return CompleteTask(query);
  }

  // ---- add a task ----
  final taskTo = RegExp(
    r'^(add|put|create|plan|schedule)( a| the)?( new)?( task)?:? (.+?)( to| in| on| for)( my)? (today|tomorrow|sprint|tasks|task list|plan|list|day|todo|to-do|to do)( list| plan)?$',
  ).firstMatch(s);
  if (taskTo != null) {
    final text = _stripFillers(taskTo.group(5)!);
    final date = taskTo.group(8) == 'tomorrow' ? today.add(const Duration(days: 1)) : today;
    if (text.isNotEmpty) return AddTask(_capital(_orig(input, text)), date);
  }
  final taskNew = RegExp(r'^(add|new|create)( a)? task:? (.+)$').firstMatch(s);
  if (taskNew != null) {
    final w = _extractWhen(' ${taskNew.group(3)}', now);
    final text = _stripFillers(w.rest);
    if (text.isNotEmpty) return AddTask(_capital(_orig(input, text)), w.day ?? today);
  }

  // ---- questions ----
  if (RegExp(r'\b(bp|blood pressure|heart rate|pulse rate|my pulse|pressure)\b').hasMatch(s)) return const Ask(Topic.bp);
  if (RegExp(r'\b(hours?|timesheet|time sheet|salary)\b').hasMatch(s)) return const Ask(Topic.hours);
  final teamsWords = RegExp(r'\b(teams|email|mail|inbox|attention|ask(ed)? me|action items?|pending for me|need(s)? me|pulse|chats?|messages?)\b');
  if (teamsWords.hasMatch(s)) return const Ask(Topic.teams);
  if (RegExp(r'\bgoals?\b').hasMatch(s)) return const Ask(Topic.goals);
  if (RegExp(r'\bnotes?\b').hasMatch(s)) return const Ask(Topic.notes);
  if (RegExp(r'\b(reminders?|alarms?)\b').hasMatch(s) && !s.startsWith('set')) return const Ask(Topic.reminders);
  if (RegExp(r'\btomorrow\b').hasMatch(s) && RegExp(r'\b(plan|tasks?|on|have|agenda|schedule)\b').hasMatch(s)) return const Ask(Topic.tomorrow);
  if (RegExp(r"\b(today|tasks?|plan|agenda|schedule|what'?s on|what is on|my day|left to do|pending)\b").hasMatch(s)) return const Ask(Topic.today);
  if (RegExp(r'^(help|what can you do|commands|how do i use|hi|hello|hey)$').hasMatch(s)) return const Ask(Topic.help);
  return Unknown(input);
}

/// "10 minutes", "1 hour 30 minutes", "90 seconds", "half an hour", "five min" -> seconds.
int? _duration(String s) {
  final t = _clean(s.replaceAll('-', ' '));
  if (RegExp(r'^half an? hour$').hasMatch(t)) return 1800;
  var total = 0;
  var found = false;
  for (final m in RegExp(
    r'(\d+|an?|one|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|forty five|forty) ?(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\b',
  ).allMatches(t)) {
    final n = _num(m.group(1)!) ?? 0;
    final u = m.group(2)!;
    total += u.startsWith('h') ? n * 3600 : (u.startsWith('s') ? n : n * 60);
    found = true;
  }
  return found && total > 0 && total <= 24 * 3600 ? total : null;
}

/// [fragment] (found in the lower-cased request) with the capitals you used: "ravi" -> "Ravi".
String _orig(String input, String fragment) {
  final o = _clean(input.replaceAll('’', "'"));
  final i = o.toLowerCase().indexOf(fragment);
  return i < 0 ? fragment : o.substring(i, i + fragment.length);
}

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
