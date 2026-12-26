import 'dart:async' show StreamController;

import 'package:flutter_test/flutter_test.dart';
import 'package:im_flutter_client/api.dart';
import 'package:im_flutter_client/session.dart';

typedef Event = ({String event, dynamic data});

class FakeApi implements ImApi {
  final feed = StreamController<Event>(sync: true);
  final cursors = <String?>[];
  final queued = <List<Json>>[];
  final calls = <({String prompt, bool personal})>[];
  ApiException? failure;
  @override
  Future<Json> login(
    String username,
    String password, {
    bool register = false,
  }) async => throw UnimplementedError();
  @override
  Stream<Event> events({String? prompt, bool personal = false}) {
    if (prompt == null) return feed.stream;
    calls.add((prompt: prompt, personal: personal));
    return Stream<Event>.fromIterable([
      (event: 'question', data: {'id': '11'}),
      (event: 'delta', data: 'hello'),
      (event: 'done', data: {'id': '12'}),
    ]);
  }

  @override
  Future<List<Json>> history({
    bool personal = false,
    String? before,
    String? after,
  }) async {
    if (failure != null) throw failure!;
    cursors.add(after);
    return queued.isEmpty ? [] : queued.removeAt(0);
  }

  @override
  Future<Json> send(String text) async {
    if (failure != null) throw failure!;
    return {'id': '2'};
  }

  @override
  void close() => feed.close();
  @override
  void cancelAsk() {}
}

void main() {
  late Session session;
  late FakeApi api;
  setUp(() {
    api = FakeApi();
    session = Session(api, {'id': '1', 'username': 'A'});
  });
  tearDown(() => session.dispose());

  test('高位实时消息不跳过空洞，按服务端游标补满多页并去重', () async {
    api.queued.addAll([
      [
        {'id': '1'},
      ],
      List.generate(50, (i) => <String, dynamic>{'id': '${i + 2}'}),
      [
        {'id': '52'},
        {'id': '53'},
      ],
    ]);
    session.start();
    api.feed.add((event: 'message', data: {'id': '53'}));
    api.feed.add((event: 'gap', data: 51));
    await Future<void>.delayed(Duration.zero);
    expect(api.cursors, [null, '1', '51']);
    expect(session.rooms[0].messages.length, 53);
    expect(session.rooms[0].messages.last['id'], '53');
  });
  test('私人问题和公开 @AI 使用不同参数及消息列表', () async {
    var accepted = 0;
    await session.submit(1, '个人问题', () => accepted++);
    expect(session.rooms[0].messages, isEmpty);
    expect(session.rooms[1].messages, hasLength(2));
    await session.submit(0, '@AI 公开问题', () => accepted++);
    expect(api.calls, [
      (prompt: '个人问题', personal: true),
      (prompt: '公开问题', personal: false),
    ]);
    expect(accepted, 2);
    expect(session.rooms[0].messages, hasLength(2));
    expect(session.partial, isEmpty);
  });
  test('发送失败保留草稿，手动重试成功才清空', () async {
    var draft = '请保留';
    api.failure = ApiException(503, '稍后重试');
    await session.submit(0, draft, () => draft = '');
    expect(draft, '请保留');
    expect(session.issues.first, '稍后重试');
    expect(session.busy, isFalse);
    api.failure = null;
    await session.submit(0, draft, () => draft = '');
    expect(draft, isEmpty);
    expect(session.rooms.first.messages, hasLength(1));
  });
  test('过期后停止请求', () async {
    api.failure = ApiException(401, '已过期');
    await session.sync(1);
    expect(session.expired, isTrue);
    api.failure = null;
    await session.sync(0);
    expect(api.cursors, isEmpty);
  });
  test('超长内容和空提问不提交', () async {
    await session.submit(0, '@ai ', () => fail('不可丢失草稿'));
    await session.submit(1, '问' * 1001, () => fail('不可丢失草稿'));
    expect(api.calls, isEmpty);
    expect(session.issues.every((s) => s.isNotEmpty), isTrue);
  });
}
