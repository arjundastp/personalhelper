import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'bp.dart';

/// Health: blood pressure readings, morning/night reminders. Stored on the phone (native side,
/// key "health"), included in backups, and never sent anywhere unless you share a report.
class HealthState extends ChangeNotifier {
  HealthState({MethodChannel? channel}) : _ch = channel ?? const MethodChannel('remindly/native');
  static final HealthState instance = HealthState();
  final MethodChannel _ch;

  bool enabled = false;
  bool morningOn = true;
  int morningMin = 8 * 60; // 8:00 AM
  bool nightOn = true;
  int nightMin = 21 * 60; // 9:00 PM
  List<BpReading> readings = []; // newest first
  int nextId = 1;

  DateTime Function() now = DateTime.now;

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'morningOn': morningOn,
    'morningMin': morningMin,
    'nightOn': nightOn,
    'nightMin': nightMin,
    'nextId': nextId,
    'readings': readings.map((r) => r.toJson()).toList(),
  };

  void fromJson(Map<String, dynamic> j) {
    enabled = j['enabled'] as bool? ?? false;
    morningOn = j['morningOn'] as bool? ?? true;
    morningMin = (j['morningMin'] as num?)?.toInt() ?? 8 * 60;
    nightOn = j['nightOn'] as bool? ?? true;
    nightMin = (j['nightMin'] as num?)?.toInt() ?? 21 * 60;
    nextId = (j['nextId'] as num?)?.toInt() ?? 1;
    readings = ((j['readings'] as List?) ?? const []).map((e) => BpReading.fromJson(Map<String, dynamic>.from(e as Map))).toList()
      ..sort((a, b) => b.at.compareTo(a.at));
  }

  Future<void> load() async {
    try {
      fromJson(jsonDecode(await _ch.invokeMethod<String>('getHealth') ?? '{}') as Map<String, dynamic>);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> save() async {
    readings.sort((a, b) => b.at.compareTo(a.at));
    notifyListeners();
    try {
      await _ch.invokeMethod('saveHealth', jsonEncode(toJson()));
    } catch (_) {}
  }

  Future<void> setEnabled(bool on) async {
    enabled = on;
    await save();
  }

  Future<void> update(void Function(HealthState s) change) async {
    change(this);
    await save();
  }

  Future<BpReading> add({required int sys, required int dia, int pulse = 0, DateTime? at, String? slot, String note = ''}) async {
    final t = at ?? now();
    final r = BpReading(id: nextId++, at: t, sys: sys, dia: dia, pulse: pulse, slot: slot ?? BpSlot.forTime(t), note: note.trim());
    readings.add(r);
    await save();
    return r;
  }

  Future<void> replace(BpReading r) async {
    final i = readings.indexWhere((x) => x.id == r.id);
    if (i >= 0) readings[i] = r;
    await save();
  }

  Future<void> delete(int id) async {
    readings.removeWhere((r) => r.id == id);
    await save();
  }

  BpReading? get latest => readings.isEmpty ? null : readings.first;

  List<BpReading> on(DateTime day) => readings.where((r) => r.at.year == day.year && r.at.month == day.month && r.at.day == day.day).toList();

  /// Today's morning / night readings (latest of each), or null.
  BpReading? todayIn(String slot) {
    for (final r in on(now())) {
      if (r.slot == slot) return r;
    }
    return null;
  }

  BpStats stats(int days) {
    final t = now();
    final from = days <= 0 ? (readings.isEmpty ? t : readings.last.at) : t.subtract(Duration(days: days - 1));
    return BpStats.of(readings, from, t);
  }

  /// Bundles the report page images (rendered by the app, A4) into a PDF and returns its file path.
  Future<String> makePdf(List<Uint8List> pages, {required String fileName}) async {
    final path = await _ch.invokeMethod<String>('imagesToPdf', {'name': fileName, 'pages': pages});
    if (path == null) throw 'Could not make the PDF';
    return path;
  }

  /// Writes the CSV to a file and returns its path.
  Future<String> makeCsv(BpStats s) async {
    final path = await _ch.invokeMethod<String>('writeReport', {
      'name': 'BP-readings-${s.toJson()['from']}-to-${s.toJson()['to']}.csv',
      'text': bpCsv(s.readings),
    });
    if (path == null) throw 'Could not make the file';
    return path;
  }

  /// Opens Android's share sheet (WhatsApp, Gmail, Drive …) for a report file.
  Future<void> share(String path, {required String mime}) => _ch.invokeMethod('shareFile', {'path': path, 'mime': mime});

  /// Lets you pick where to save the report on the phone. Returns 'saved' or 'cancelled'.
  Future<String?> saveAs(String path, {required String mime}) => _ch.invokeMethod<String>('saveFileAs', {'path': path, 'mime': mime});
}
