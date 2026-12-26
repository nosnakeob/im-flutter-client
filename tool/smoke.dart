// Creates temporary accounts and data. Only for an isolated test server.
import 'dart:async';
import 'dart:math';

import 'dart:io';

import 'package:im_flutter_client/api.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main(List<String> args) async {
  if (args.length != 2 || args.last != '--disposable') {
    throw ArgumentError('Requires PORT --disposable');
  }
  final origin = 'http://127.0.0.1:${int.parse(args.first)}';
  final a = ImApi(origin), b = ImApi(origin);
  final random = Random.secure();
  String nonce() =>
      List.generate(10, (_) => random.nextInt(256).toRadixString(16)).join();
  final received = <Json>[];
  final ready = Completer<void>();
  final delivery = Completer<void>();
  try {
    for (final api in [a, b]) {
      final name = 'im${nonce()}';
      final user = await api.login(name, 'A9!${nonce()}', register: true);
      check(user['username'] == name, 'profile');
    }
    stdout.writeln('PASS register/login/status x2');
    final sub = b.events().listen((e) {
      if (e.event == 'ready') ready.complete();
      if (e.event == 'message') {
        received.add(e.data as Json);
        if (!delivery.isCompleted) delivery.complete();
      }
    });
    await ready.future.timeout(const Duration(seconds: 8));
    final first = await a.send('跨端测试 🦀');
    await delivery.future.timeout(const Duration(seconds: 8));
    check(
      received.first['id'] == first['id'] &&
          received.first['content']['text'] == '跨端测试 🦀',
      'broadcast',
    );
    final next = await a.send('第二条');
    check(
      (await b.history(after: first['id'])).single['id'] == next['id'],
      'after',
    );
    check(
      (await b.history(before: next['id'])).last['id'] == first['id'],
      'before',
    );
    stdout.writeln('PASS public SSE, Unicode and both paging directions');
    final events = await a
        .events(prompt: '请只回复你好。', personal: true)
        .timeout(const Duration(seconds: 120))
        .toList();
    check(
      events.first.event == 'question' && events.last.event == 'done',
      'assistant events ${events.map((e) => e.event).toList()}',
    );
    final answer = events.last.data as Json;
    check(
      events.any((e) => e.event == 'delta') &&
          answer['content']['text'].isNotEmpty,
      'no response',
    );
    check(
      (await a.history(personal: true)).last['id'] == answer['id'],
      'owner',
    );
    check((await b.history(personal: true)).isEmpty, 'isolation');
    check(
      (await b.history()).last['id'] == next['id'] &&
          received.every(
            (m) => m['id'] == first['id'] || m['id'] == next['id'],
          ),
      'leak',
    );
    stdout.writeln(
      'PASS private AI question/delta/done, history, account separation and public isolation',
    );
    final public = await a
        .events(prompt: '请只回复收到。')
        .timeout(const Duration(seconds: 120))
        .toList();
    check(public.last.event == 'done', 'public assistant failed');
    final lastId = public.last.data['id'];
    for (var i = 0; i < 40 && received.last['id'] != lastId; i++) {
      await Future.delayed(const Duration(milliseconds: 50));
    }
    check(
      received.last['id'] == lastId && (await b.history()).last['id'] == lastId,
      'public assistant delivery',
    );
    stdout.writeln('PASS public AI visible via SSE and stored history');
    await sub.cancel();
  } finally {
    a.close();
    b.close();
  }
}
