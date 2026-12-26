import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef Json = Map<String, dynamic>;

/// 业务异常：code 为错误码（401/499/-1 等），message 为中文描述。
class ApiException implements Exception {
  final int code;
  final String message;

  ApiException(this.code, this.message);

  @override
  String toString() => 'ApiException($code, $message)';
}

/// IM 网络层：直连 http/https（本机或公网），禁止跟随重定向，
/// 登录 token 仅保存在内存中，超时与中断均以中文异常报告。
class ImApi {
  ImApi(String origin) {
    final uri = Uri.parse(origin);
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw ArgumentError('origin 必须为 http:// 或 https:// 协议');
    }
    if (uri.host.isEmpty) {
      throw ArgumentError('origin 必须包含有效主机名');
    }
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      throw ArgumentError('origin 不得包含查询参数或片段');
    }
    if (uri.path.isNotEmpty && uri.path != '/') {
      throw ArgumentError('origin 不得包含路径：${uri.path}');
    }
    if (uri.scheme == 'http' &&
        !const {'127.0.0.1', 'localhost', '::1'}.contains(uri.host)) {
      throw ArgumentError('远程服务请使用 HTTPS');
    }
    _origin = origin.endsWith('/')
        ? origin.substring(0, origin.length - 1)
        : origin;
  }

  late final String _origin;
  String? _token;
  final HttpClient _client = HttpClient()..connectionTimeout = _timeout;
  bool _closed = false;

  final _streams = <HttpClient>{};
  void Function()? _stopAsk;
  static const _timeout = Duration(seconds: 15);

  void _ensureOpen() {
    if (_closed) throw StateError('连接已关闭');
  }

  Future<HttpClientResponse> _request(
    HttpClient client,
    String path, {
    Json? body,
    Map<String, String>? query,
  }) async {
    _ensureOpen();
    final uri = Uri.parse('$_origin$path')
        .replace(queryParameters: query?.isEmpty == true ? null : query);
    final req = await client.openUrl(body == null ? 'GET' : 'POST', uri);
    req.followRedirects = false;
    if (_token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    return req.close().timeout(
      _timeout,
      onTimeout: () {
        req.abort();
        throw ApiException(-1, '请求超时，请检查网络后重试');
      },
    );
  }

  void _check(int status, String path) {
    if (status == 409 && path == '/auth/register') {
      throw ApiException(409, '用户名已存在');
    }
    if (status == 401) {
      throw ApiException(
        401,
        path == '/auth/login' ? '用户名或密码错误' : '登录已失效，请重新登录',
      );
    }
    if (status >= 300 && status < 400) {
      throw ApiException(status, '请求被重定向，已拒绝跟随');
    }
    if (status != 200) throw ApiException(status, '请求失败，HTTP $status');
  }

  Future<dynamic> _data(
    String path, {
    Json? body,
    Map<String, String>? query,
  }) async {
    final response = await _request(_client, path, body: body, query: query);
    final text = await response
        .timeout(_timeout)
        .transform(utf8.decoder)
        .join();
    _check(response.statusCode, path);
    final decoded = jsonDecode(text);
    if (decoded is! Json) throw ApiException(-1, '响应格式无效');
    final code = decoded['code'];
    if (code != 200) {
      throw ApiException(
        code is int ? code : -1,
        decoded['message']?.toString() ?? '接口请求失败',
      );
    }
    return decoded['data'];
  }

  Future<Json> _postJson(String path, Json body) async {
    final data = await _data(path, body: body);
    if (data == null && path == '/auth/register') return {};
    if (data is! Json) throw ApiException(-1, '响应缺少数据');
    return data;
  }

  /// 登录：register=true 时先 POST /auth/register 再 POST /auth/login，
  /// 均传 {username,password}；取 data.token 存入内存（后续以 Bearer 携带），
  /// 最后 GET /user/status 返回用户 {id,username}。
  Future<Json> login(
    String username,
    String password, {
    bool register = false,
  }) async {
    _ensureOpen();
    if (register) {
      await _postJson('/auth/register', {
        'username': username,
        'password': password,
      });
    }
    final data = await _postJson('/auth/login', {
      'username': username,
      'password': password,
    });
    final token = data['token'];
    if (token is! String || token.isEmpty) {
      throw ApiException(-1, '登录失败：响应未包含 token');
    }
    _token = token;
    final user = await _data('/user/status');
    if (user is! Json || user['id'] == null || user['username'] is! String) {
      throw ApiException(-1, '用户信息不完整');
    }
    return user;
  }

  /// 历史：personal=false 走 GET /chat/history（before/after 为十进制字符串），
  /// personal=true 走 GET /assistant。
  Future<List<Json>> history({
    bool personal = false,
    String? before,
    String? after,
  }) async {
    _ensureOpen();
    final path = personal ? '/assistant' : '/chat/history';
    final query = <String, String>{};
    if (before != null) {
      query['before'] = before;
    }
    if (after != null) {
      query['after'] = after;
    }
    if (query.length > 1 ||
        query.values.any((id) => !RegExp(r'^[1-9][0-9]*$').hasMatch(id))) {
      throw ArgumentError('无效的分页参数');
    }
    final data = await _data(path, query: query);
    final list = data is Json ? data['messages'] : data;
    if (list is! List) throw ApiException(-1, '消息列表格式无效');
    return List<Json>.from(list);
  }

  /// 发送文本消息到固定会话。
  Future<Json> send(String text) async {
    _ensureOpen();
    return _postJson('/chat', {
      'conversation_id': '00000000-0000-4000-8000-000000000001',
      'type': 'text',
      'content': {'text': text},
    });
  }

  // Each stream owns a connection. Leaving one chat must not cancel another.
  Stream<({String event, dynamic data})> events({
    String? prompt,
    bool personal = false,
  }) {
    _ensureOpen();
    final ask = prompt != null && prompt.isNotEmpty;
    late StreamController<({String event, dynamic data})> out;
    final client = HttpClient()..connectionTimeout = _timeout;
    void stop() {
      if (!out.isClosed) {
        out.addError(ApiException(499, 'AI 请求已主动取消'));
        out.close();
      }
      client.close(force: true);
    }

    void release() {
      if (_stopAsk == stop) _stopAsk = null;
      _streams.remove(client);
      client.close(force: true);
    }

    Future<void> run() async {
      try {
        _ensureOpen();
        if (ask) {
          if (_stopAsk != null) throw ApiException(409, '请等待当前回复结束');
          _stopAsk = stop;
        }
        _streams.add(client);
        final path = ask ? '/assistant' : '/chat';
        final response = await _request(
          client,
          path,
          body: ask ? {'text': prompt, 'public': !personal} : null,
        );
        _check(response.statusCode, path);
        if (response.headers.contentType?.mimeType != 'text/event-stream') {
          throw ApiException(-1, '服务器未返回事件流');
        }
        if (!ask) out.add((event: 'ready', data: null));
        var name = 'message';
        final lines = <String>[];
        await for (final line
            in response
                .timeout(const Duration(seconds: 75))
                .transform(utf8.decoder)
                .transform(const LineSplitter())) {
          if (out.isClosed || !out.hasListener) return;
          if (line.isEmpty) {
            if (lines.isNotEmpty) {
              out.add((event: name, data: jsonDecode(lines.join('\n'))));
              if (ask && (name == 'done' || name == 'error')) return;
            }
            lines.clear();
            name = 'message';
          } else if (line.startsWith('event:')) {
            name = line.substring(6).trim();
          } else if (line.startsWith('data:')) {
            lines.add(line.substring(5).trimLeft());
          }
        }
        if (ask) throw ApiException(-1, 'AI 流意外中断，未收到 done 事件');
      } catch (e, st) {
        if (!out.isClosed && out.hasListener) out.addError(e, st);
      } finally {
        release();
        if (!out.isClosed) out.close();
      }
    }

    out = StreamController(onListen: run, onCancel: release);
    return out.stream;
  }

  void cancelAsk() => _stopAsk?.call();
  void close() {
    _closed = true;
    _token = null;
    _client.close(force: true);
    for (final client in _streams.toList()) {
      client.close(force: true);
    }
  }
}
