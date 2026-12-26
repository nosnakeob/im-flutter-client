import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:im_flutter_client/api.dart';

typedef _Ev = ({String event, dynamic data});

class _MockState {
  bool badCredentials = false;
  bool noDone = false;
  bool askError = false;
  String? token;
  Map<String, dynamic>? lastAssistantBody;
}

String _envelope(int code, dynamic data, String message) {
  return jsonEncode({'code': code, 'data': data, 'message': message});
}

Future<Map<String, dynamic>> _readJson(HttpRequest request) async {
  final text = await utf8.decoder.bind(request).join();
  return jsonDecode(text) as Map<String, dynamic>;
}

Future<bool> _requireToken(
  HttpRequest request,
  _MockState state,
  HttpResponse response,
) async {
  final auth = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
  if (state.token == null || auth != 'Bearer ${state.token}') {
    response.statusCode = HttpStatus.unauthorized;
    response.headers.contentType = ContentType.json;
    response.write(_envelope(401, null, '登录已失效，请重新登录'));
    await response.close();
    return false;
  }
  return true;
}

/// 公共 SSE 流：UTF8 中文跨块、CRLF、注释行、gap 数字、多行 data。
Future<void> _chatSse(HttpResponse response) async {
  response.headers.contentType = ContentType('text', 'event-stream');
  response.bufferOutput = false;
  response.headers.set('cache-control', 'no-cache');

  // 事件1：中文跨块 + CRLF（切断在“界”的 UTF-8 码点中间）
  final bytes = utf8.encode('event: message\r\ndata: {"text": "你好世界"}\r\n\r\n');
  final cut = bytes.indexOf(utf8.encode('界').first);
  response.add(bytes.sublist(0, cut + 1));
  await Future.delayed(const Duration(milliseconds: 80));
  response.add(bytes.sublist(cut + 1));
  await Future.delayed(const Duration(milliseconds: 80));

  // 注释行（应被忽略）
  response.add(utf8.encode(': 这是一行注释\r\n\r\n'));
  await Future.delayed(const Duration(milliseconds: 80));

  // gap 数字
  response.add(utf8.encode('event: gap\r\ndata: 42\r\n\r\n'));
  await Future.delayed(const Duration(milliseconds: 80));

  // 多行 data 拼接
  response.add(
    utf8.encode('event: message\r\ndata: {"text":\r\ndata: "甲乙"}\r\n\r\n'),
  );
  await Future.delayed(const Duration(milliseconds: 80));

  // 收尾
  response.add(utf8.encode('event: message\r\ndata: {"text": "收尾"}\r\n\r\n'));
  await response.close();
}

/// AI SSE 流：question 对象、delta 字符串（中文跨块）、done 对象。
Future<void> _assistantSse(
  HttpResponse response,
  _MockState state,
  String text,
) async {
  response.headers.contentType = ContentType('text', 'event-stream');
  response.bufferOutput = false;
  response.headers.set('cache-control', 'no-cache');

  response.add(
    utf8.encode('event: question\r\ndata: {"text": "$text"}\r\n\r\n'),
  );
  await Future.delayed(const Duration(milliseconds: 300));

  if (state.askError) {
    response.add(utf8.encode('event: error\r\ndata: "服务开小差了，请稍后再试"\r\n\r\n'));
    await Future.delayed(const Duration(milliseconds: 80));
    await response.close();
    return;
  }

  // delta 分两块发送，中文跨块（切断在“好”的码点中间）
  final delta = utf8.encode('event: delta\r\ndata: "正在思考：你好，世界"\r\n\r\n');
  final cut = delta.indexOf(utf8.encode('好').first);
  response.add(delta.sublist(0, cut + 1));
  await Future.delayed(const Duration(milliseconds: 80));
  response.add(delta.sublist(cut + 1));
  await Future.delayed(const Duration(milliseconds: 300));

  if (state.noDone) {
    // 无 done 直接断开
    await response.close();
    return;
  }

  response.add(utf8.encode('event: done\r\ndata: {"text": "完整回答"}\r\n\r\n'));
  await response.close();
}

Future<void> _handle(HttpRequest request, _MockState state) async {
  final method = request.method;
  final path = request.uri.path;
  final response = request.response;

  try {
    if (method == 'POST' && path == '/auth/register') {
      await _readJson(request);
      response.headers.contentType = ContentType.json;
      response.write(_envelope(200, null, '注册成功'));
      await response.close();
      return;
    }

    if (method == 'POST' && path == '/auth/login') {
      final body = await _readJson(request);
      if (state.badCredentials ||
          body['username'] != 'alice' ||
          body['password'] != 'pw123') {
        response.statusCode = HttpStatus.unauthorized;
        response.headers.contentType = ContentType.json;
        response.write(_envelope(401, null, '用户名或密码错误'));
        await response.close();
        return;
      }
      state.token = 'tok-${body['username']}';
      response.headers.contentType = ContentType.json;
      response.write(
        _envelope(200, {
          'token': state.token,
          'username': body['username'],
        }, '登录成功'),
      );
      await response.close();
      return;
    }

    if (method == 'GET' && path == '/user/status') {
      if (!await _requireToken(request, state, response)) return;
      response.headers.contentType = ContentType.json;
      response.write(_envelope(200, {'id': 1, 'username': 'alice'}, 'ok'));
      await response.close();
      return;
    }

    if (method == 'GET' && path == '/chat/history') {
      if (!await _requireToken(request, state, response)) return;
      final before = request.uri.queryParameters['before'];
      final after = request.uri.queryParameters['after'];
      response.headers.contentType = ContentType.json;
      response.write(
        _envelope(200, [
          {'id': 'm1', 'text': '第一条', 'before': before, 'after': after},
          {'id': 'm2', 'text': '第二条', 'before': before, 'after': after},
        ], 'ok'),
      );
      await response.close();
      return;
    }

    if (method == 'GET' && path == '/assistant') {
      if (!await _requireToken(request, state, response)) return;
      response.headers.contentType = ContentType.json;
      response.write(
        _envelope(200, [
          {'id': 'p1', 'text': '个人第一条'},
          {'id': 'p2', 'text': '个人第二条'},
        ], 'ok'),
      );
      await response.close();
      return;
    }

    if (method == 'POST' && path == '/chat') {
      if (!await _requireToken(request, state, response)) return;
      final body = await _readJson(request);
      final conv = body['conversation_id'];
      final text = (body['content'] as Map<String, dynamic>)['text'];
      response.headers.contentType = ContentType.json;
      response.write(
        _envelope(200, {
          'id': 'm-new',
          'conversation_id': conv,
          'text': text,
        }, 'ok'),
      );
      await response.close();
      return;
    }

    if (method == 'GET' && path == '/chat') {
      if (!await _requireToken(request, state, response)) return;
      await _chatSse(response);
      return;
    }

    if (method == 'POST' && path == '/assistant') {
      if (!await _requireToken(request, state, response)) return;
      final body = await _readJson(request);
      state.lastAssistantBody = body;
      await _assistantSse(response, state, body['text'] as String);
      return;
    }

    response.statusCode = HttpStatus.notFound;
    response.write('not found: $method $path');
    await response.close();
  } catch (e) {
    try {
      response.statusCode = HttpStatus.internalServerError;
      response.write('$e');
      await response.close();
    } catch (_) {
      // 响应已关闭，忽略
    }
  }
}

void main() {
  late HttpServer server;
  late String origin;
  late _MockState state;

  setUp(() async {
    state = _MockState();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = 'http://${server.address.host}:${server.port}';
    server.listen((request) => _handle(request, state));
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Future<ImApi> authed() async {
    final api = ImApi(origin);
    await api.login('alice', 'pw123');
    return api;
  }

  group('origin 校验', () {
    test('拒绝明文远端和内嵌凭据', () {
      expect(() => ImApi('http://im.example.org'), throwsArgumentError);
      expect(() => ImApi('https://bad@im.example.org'), throwsArgumentError);
    });
    test('非法协议抛 ArgumentError', () {
      expect(() => ImApi('ftp://localhost:8080'), throwsArgumentError);
      expect(() => ImApi('localhost:8080'), throwsArgumentError);
    });

    test('无主机名抛 ArgumentError', () {
      expect(() => ImApi('http://'), throwsArgumentError);
    });

    test('带路径抛 ArgumentError', () {
      expect(() => ImApi('http://localhost:8080/api'), throwsArgumentError);
    });

    test('带查询或片段抛 ArgumentError', () {
      expect(() => ImApi('http://localhost:8080?a=1'), throwsArgumentError);
      expect(() => ImApi('http://localhost:8080#f'), throwsArgumentError);
    });
  });

  group('登录链路', () {
    test('注册后登录并获取用户', () async {
      final api = ImApi(origin);
      final user = await api.login('alice', 'pw123', register: true);
      expect(user['id'], 1);
      expect(user['username'], 'alice');
      api.close();
    });

    test('直接登录获取用户', () async {
      final api = ImApi(origin);
      final user = await api.login('alice', 'pw123');
      expect(user['id'], 1);
      expect(user['username'], 'alice');
      api.close();
    });

    test('密码错误抛 ApiException(401)', () async {
      state.badCredentials = true;
      final api = ImApi(origin);
      try {
        await api.login('alice', 'wrong');
        fail('应抛出 ApiException');
      } on ApiException catch (e) {
        expect(e.code, 401);
        expect(e.message, contains('用户名或密码错误'));
      }
      api.close();
    });

    test('token 仅存内存：未登录访问受保护接口 401', () async {
      final api = ImApi(origin);
      try {
        await api.history();
        fail('应抛出 ApiException');
      } on ApiException catch (e) {
        expect(e.code, 401);
      }
      api.close();
    });
  });

  group('历史消息', () {
    test('before 十进制字符串', () async {
      final api = await authed();
      final list = await api.history(before: '10');
      expect(list.length, 2);
      expect(list.first['before'], '10');
      expect(list.first['text'], '第一条');
      api.close();
    });

    test('after 参数', () async {
      final api = await authed();
      final list = await api.history(after: '5');
      expect(list.length, 2);
      expect(list.first['after'], '5');
      api.close();
    });

    test('无参数', () async {
      final api = await authed();
      final list = await api.history();
      expect(list.length, 2);
      expect(list.first['before'], isNull);
      api.close();
    });

    test('个人历史走 GET /assistant', () async {
      final api = await authed();
      final list = await api.history(personal: true);
      expect(list.length, 2);
      expect(list.first['text'], '个人第一条');
      api.close();
    });
  });

  group('发送消息', () {
    test('POST /chat 返回消息', () async {
      final api = await authed();
      final msg = await api.send('你好，世界');
      expect(msg['conversation_id'], '00000000-0000-4000-8000-000000000001');
      expect(msg['text'], '你好，世界');
      api.close();
    });
  });

  group('公共事件流', () {
    test('ready 首事件、message 对象/数字、CRLF、注释、多行、UTF8 跨块', () async {
      final api = await authed();
      final events = await api.events().toList();
      expect(events.first.event, 'ready');
      expect(events.first.data, isNull);
      final messages = events.where((e) => e.event == 'message').toList();
      expect(messages.length, 3);
      expect(messages[0].data, {'text': '你好世界'});
      expect(events.singleWhere((e) => e.event == 'gap').data, 42);
      expect(messages[1].data, {'text': '甲乙'});
      expect(messages[2].data, {'text': '收尾'});
      api.close();
    });

    test('未登录公共流 401', () async {
      final api = ImApi(origin);
      await expectLater(api.events().toList(), throwsA(isA<ApiException>()));
      api.close();
    });
  });

  group('AI 事件流', () {
    test('question 对象、delta 字符串、done 对象、public 字段', () async {
      final api = await authed();
      final events = await api.events(prompt: '今天天气如何').toList();
      expect(state.lastAssistantBody!['text'], '今天天气如何');
      expect(state.lastAssistantBody!['public'], isTrue);
      expect(events.first.event, 'question');
      expect(events.first.data, {'text': '今天天气如何'});
      final deltas = events.where((e) => e.event == 'delta').toList();
      expect(deltas.length, 1);
      expect(deltas.first.data, '正在思考：你好，世界');
      expect(deltas.first.data, isA<String>());
      expect(events.last.event, 'done');
      expect(events.last.data, {'text': '完整回答'});
      api.close();
    });

    test('personal 模式 public 字段为 false', () async {
      final api = await authed();
      await api.events(prompt: '个人问题', personal: true).toList();
      expect(state.lastAssistantBody!['public'], isFalse);
      api.close();
    });

    test('error 事件为字符串', () async {
      state.askError = true;
      final api = await authed();
      final events = await api.events(prompt: '出错了').toList();
      final errors = events.where((e) => e.event == 'error').toList();
      expect(errors.length, 1);
      expect(errors.first.data, '服务开小差了，请稍后再试');
      expect(errors.first.data, isA<String>());
      api.close();
    });

    test('无 done 中断报错', () async {
      state.noDone = true;
      final api = await authed();
      try {
        await api.events(prompt: '问题').toList();
        fail('应抛出 ApiException');
      } on ApiException catch (e) {
        expect(e.message, contains('未收到 done 事件'));
      }
      api.close();
    });

    test('未登录 AI 流 401', () async {
      final api = ImApi(origin);
      try {
        await api.events(prompt: '问题').toList();
        fail('应抛出 ApiException');
      } on ApiException catch (e) {
        expect(e.code, 401);
      }
      api.close();
    });

    test('结束公共订阅时仍能收到私人回复', () async {
      final api = await authed();
      final reply = api.events(prompt: '继续', personal: true).last;
      await api.events().first;
      expect((await reply).event, 'done');
      api.close();
    });
    test('主动取消 AI 不影响公共流', () async {
      final api = await authed();
      final publicEvents = <_Ev>[];
      final askEvents = <_Ev>[];

      final publicFuture = api.events().forEach(publicEvents.add);
      final askFuture = api.events(prompt: '取消我').forEach(askEvents.add);

      await Future.delayed(const Duration(milliseconds: 150));
      expect(askEvents.any((e) => e.event == 'question'), isTrue);

      api.cancelAsk();

      try {
        await askFuture;
        fail('AI 流应被取消并报错');
      } on ApiException catch (e) {
        expect(e.code, 499);
        expect(e.message, contains('取消'));
      }

      await publicFuture;
      expect(publicEvents.first.event, 'ready');
      expect(publicEvents.where((e) => e.event == 'message').length, 3);
      api.close();
    });
  });

  group('关闭', () {
    test('close 取消进行中的请求', () async {
      final api = await authed();
      final future = api.events().toList();
      api.close();
      await expectLater(future, throwsA(anything));
    });
  });
}
