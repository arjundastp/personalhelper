import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remindly/team/team_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // flutter_test fakes all HTTP with 400s; these tests talk to a real local server.
  HttpOverrides.global = null;
  // saveTeam goes to the native side; ignore it in tests.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('remindly/native'), (call) async => null);

  final y = DateTime.now().subtract(const Duration(days: 1));
  final yesterday = '${y.year}-${y.month.toString().padLeft(2, '0')}-${y.day.toString().padLeft(2, '0')}';
  late HttpServer server;
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) {
      req.response.headers.contentType = ContentType.json;
      if (req.uri.path == '/health') {
        req.response.write(jsonEncode({'ok': true}));
      } else if (req.uri.path == '/summaries') {
        final ok = req.headers.value('authorization') == 'Bearer good-key';
        req.response.statusCode = ok ? 200 : 401;
        req.response.write(ok ? jsonEncode([{'date': yesterday, 'highlights': ['x'], 'actions': [], 'chats': []}]) : '{"error":"unauthorised"}');
      } else {
        req.response.statusCode = 404;
      }
      req.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  TeamState team(String base, String key) => TeamState.forTest()
    ..enabled = true
    ..mode = 'endpoint'
    ..endpointUrl = base
    ..readKey = key;

  test('health: online with a round-trip time', () async {
    final t = team('http://127.0.0.1:${server.port}', 'good-key');
    expect(await t.checkHealth(), isTrue);
    expect(t.serverOk, isTrue);
    expect(t.serverMs, isNotNull);
    expect(t.serverChecked, greaterThan(0));
  });

  test('health: offline when nothing answers, and fetch says the server is not reachable', () async {
    final port = server.port;
    await server.close(force: true);
    final t = team('http://127.0.0.1:$port', 'good-key');
    expect(await t.checkHealth(), isFalse);
    expect(t.serverOk, isFalse);
    final e = await t.fetchFromEndpoint();
    expect(e, contains('not reachable'));
  });

  test('server up but wrong key: says the key was not accepted', () async {
    final t = team('http://127.0.0.1:${server.port}', 'wrong');
    final e = await t.fetchFromEndpoint();
    expect(e, contains('read key was not accepted'));
  });

  test('connect checks health first, then fetches', () async {
    final t = TeamState.forTest()..enabled = true;
    expect(await t.connectEndpoint('http://127.0.0.1:${server.port}/', 'good-key'), isNull);
    expect(t.serverOk, isTrue);
    expect(t.summaries.single.date, yesterday);
  });
}
