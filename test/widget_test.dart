import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:im_flutter_client/main.dart';
import 'package:im_flutter_client/session.dart';

void main() {
  test('精确排序和回放去重', () {
    final log = Timeline();
    for (final id in ['9007199254740993', '8', '9007199254740992', '8']) {
      log.merge([
        {'id': id},
      ]);
    }
    expect(log.messages.map((m) => m['id']), [
      '8',
      '9007199254740992',
      '9007199254740993',
    ]);
  });
  for (final width in [360.0, 1100.0]) {
    testWidgets('登录、离线预览、切换、退出 $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 740);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ImApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();
      expect(find.text('请填写用户名和密码'), findsOneWidget);
      await tester.ensureVisible(find.text('离线体验'));
      await tester.tap(find.text('离线体验'));
      await tester.pumpAndSettle();
      expect(find.text('公共聊天室'), findsWidgets);
      final input = find.byKey(const Key('composer'));
      await tester.enterText(input, '演示消息🦀');
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(find.text('演示消息🦀'), findsOneWidget);
      await tester.enterText(input, '大厅草稿');
      await tester.tap(find.text('私人助手').last);
      await tester.pumpAndSettle();
      expect(find.text('大厅草稿'), findsNothing);
      expect(find.text('演示消息🦀'), findsNothing);
      await tester.enterText(input, '测试');
      await tester.tap(find.byTooltip('发送'));
      await tester.pumpAndSettle();
      expect(find.text('测试'), findsOneWidget);
      await tester.tap(find.text('公共聊天室').last);
      await tester.pumpAndSettle();
      expect(find.text('大厅草稿'), findsOneWidget);
      await tester.tap(find.byTooltip('退出登录'));
      await tester.pumpAndSettle();
      expect(find.text('登录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
