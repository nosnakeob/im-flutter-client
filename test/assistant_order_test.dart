import 'dart:async' show StreamController;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:im_flutter_client/session.dart';
import 'package:im_flutter_client/workspace.dart';

import 'session_test.dart' show Event, FakeApi;

class DelayedApi extends FakeApi {
  // Complete stream cancellation within the widget test's async zone.
  final reply = StreamController<Event>(onCancel: () async {});
  @override
  Stream<Event> events({String? prompt, bool personal = false}) =>
      prompt == null ? feed.stream : reply.stream;
  @override
  void cancelAsk() => reply.close();
  @override
  void close() {
    reply.close();
    super.close();
  }
}

void main() {
  late DelayedApi api;
  late Session session;
  final input = find.byKey(const Key('composer'));
  final thinking = find.text('正在思考…');
  String draft(WidgetTester t) => t.widget<TextField>(input).controller!.text;
  Finder bubble(String text) =>
      find.descendant(of: find.byType(Bubble), matching: find.text(text));
  Future<void> send(WidgetTester t, String text, {bool personal = true}) async {
    api = DelayedApi();
    session = Session(api, {'id': 'me', 'username': '测试'});
    addTearDown(session.dispose);
    session.start();
    await t.pumpWidget(
      MaterialApp(
        home: Workspace(session: session, onLogout: () {}),
      ),
    );
    await t.pumpAndSettle();
    if (personal) {
      await t.tap(find.text('私人助手').last);
      await t.pumpAndSettle();
    }
    await t.enterText(input, text);
    await t.tap(find.byTooltip('发送'));
    await t.pump();
  }

  Event question(String text) => (
    event: 'question',
    data: {
      'id': '101',
      'sender_id': 'me',
      'sender_name': '测试',
      'timestamp': 1700000000000,
      'content': {'text': text},
    },
  );

  testWidgets('私人助手首帧先显示问题，确认后才出现思考和流式回答', (t) async {
    await send(t, '我的问题');
    expect(thinking, findsNothing);
    expect(bubble('我的问题'), findsOneWidget);
    expect(draft(t), isEmpty);
    await t.pump(const Duration(seconds: 2));
    expect(thinking, findsNothing);
    await t.enterText(input, '下一条');
    api.reply.add(question('我的问题'));
    await t.pumpAndSettle();
    expect(bubble('我的问题'), findsOneWidget);
    expect(
      t.getTopLeft(bubble('我的问题')).dy,
      lessThan(t.getTopLeft(thinking).dy),
    );
    expect(draft(t), '下一条');
    api.reply.add((event: 'delta', data: '回答中'));
    await t.pumpAndSettle();
    expect(thinking, findsNothing);
    expect(bubble('回答中'), findsOneWidget);
    api.reply.add((
      event: 'done',
      data: {
        'id': '102',
        'sender_id': null,
        'content': {'text': '完整回答', 'assistant': true, 'reply_to': '101'},
      },
    ));
    await t.pumpAndSettle();
    expect(thinking, findsNothing);
    expect(bubble('完整回答'), findsOneWidget);
    expect(bubble('我的问题'), findsOneWidget);
  });

  testWidgets('公开提问收到广播后再收到确认，问题始终只显示一次', (t) async {
    const text = '@AI 大家好';
    await send(t, text, personal: false);
    expect(bubble(text), findsOneWidget);
    expect(thinking, findsNothing);
    api.feed.add((event: 'message', data: question(text).data));
    await t.pumpAndSettle();
    expect(bubble(text), findsOneWidget);
    api.reply.add(question(text));
    await t.pumpAndSettle();
    expect(bubble(text), findsOneWidget);
    expect(thinking, findsOneWidget);
  });

  testWidgets('确认前失败撤回临时气泡、恢复草稿', (t) async {
    await send(t, '请保留');
    expect(draft(t), isEmpty);
    api.reply.add((event: 'error', data: '暂不可用'));
    api.reply.close();
    await t.pump();
    await t.pumpAndSettle();
    expect(draft(t), '请保留');
    expect(bubble('请保留'), findsNothing);
    expect(thinking, findsNothing);
  });
  testWidgets('确认前切换会话不泄漏提问，取消不覆盖后续草稿', (t) async {
    await send(t, '私人问题');
    expect(bubble('私人问题'), findsOneWidget);
    await t.enterText(input, '新草稿');
    await t.tap(find.text('公共聊天室').last);
    await t.pumpAndSettle();
    expect(bubble('私人问题'), findsNothing);
    await t.tap(find.text('私人助手').last);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('停止接收'));
    await t.pumpAndSettle();
    expect(draft(t), '新草稿');
    expect(bubble('私人问题'), findsNothing);
    expect(thinking, findsNothing);
  });
}
