import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'api.dart';

int compareId(String a, String b) =>
    a.length == b.length ? a.compareTo(b) : a.length.compareTo(b.length);

class Timeline {
  final _rows = SplayTreeMap<String, Json>(compareId);
  List<Json> messages = const [];
  void merge(Iterable<Json> batch) {
    for (final item in batch) {
      final id = item['id'] as String;
      if (!RegExp(r'^[0-9]+$').hasMatch(id)) throw const FormatException();
      _rows[id] = item;
    }
    messages = _rows.values.toList(growable: false);
  }
}

String friendly(Object e) => e is ApiException ? e.message : '连接异常，请检查服务地址或网络';

class Session extends ChangeNotifier {
  Session(this.api, this.user);
  final ImApi? api;
  final Json user;
  final rooms = [Timeline(), Timeline()];
  final issues = ['', ''];
  final loading = [false, false];
  bool get demo => api == null;
  bool online = false,
      expired = false,
      closed = false,
      hasOlder = false,
      gettingOlder = false;
  Timer? _reconnect, _poll;
  StreamSubscription<dynamic>? _feed;
  String? _cursor;
  bool _again = false;
  int? sending;
  String partial = '';
  bool _cancel = false;
  bool get busy => sending != null;
  int _seq = 0;
  int _attempt = 0;

  void _notify() {
    if (!closed) notifyListeners();
  }

  void _error(Object error, int room) {
    if (error is ApiException && error.code == 401) expired = true;
    issues[room] = friendly(error);
    _notify();
  }

  void start() {
    if (demo) {
      online = true;
      _sample(0, '林舟', '这是本地体验空间。你可以在这里试发消息，退出后记录会清空。');
      _sample(0, '苏禾', '试试切换到私人助手，两边的草稿会分别保留。');
      _sample(1, '助手', '这里是离线演示。登录服务器后可使用真正的本地模型。', ai: true);
      return;
    }
    _connect();
    unawaited(sync(0));
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => sync(0));
  }

  void _sample(
    int room,
    String name,
    String text, {
    bool mine = false,
    bool ai = false,
  }) {
    rooms[room].merge([
      {
        'id': '${++_seq}',
        'sender_id': mine ? user['id'] : null,
        'sender_name': name,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'content': {'text': text, 'assistant': ai},
      },
    ]);
  }

  void _connect() {
    if (closed || expired || demo) return;
    _reconnect?.cancel();
    _feed = api!.events().listen(
      (e) {
        if (closed) return;
        switch (e.event) {
          case 'ready':
            online = true;
            _attempt = 0;
            unawaited(sync(0));
          case 'message':
            try {
              rooms[0].merge([e.data as Json]);
            } catch (_) {
              unawaited(sync(0));
            }
          case 'gap':
            unawaited(sync(0));
        }
        _notify();
      },
      onError: (Object error) {
        _error(error, 0);
        _retry();
      },
      onDone: _retry,
      cancelOnError: true,
    );
  }

  void _retry() {
    online = false;
    if (closed || expired) return;
    _reconnect?.cancel();
    _reconnect = Timer(
      Duration(seconds: 1 << (_attempt++).clamp(0, 4)),
      _connect,
    );
    _notify();
  }

  // Advance only through contiguous history pages. Live messages can arrive out of order.
  Future<void> sync(int room) async {
    if (demo || closed || expired) return;
    if (loading[room]) {
      if (room == 0) _again = true;
      return;
    }
    loading[room] = true;
    _notify();
    try {
      do {
        if (room == 0) _again = false;
        final after = room == 0 ? _cursor : null;
        final page = await api!.history(personal: room == 1, after: after);
        if (closed) return;
        rooms[room].merge(page);
        if (room == 0) {
          if (after == null) hasOlder = page.length == 50;
          if (page.isNotEmpty) {
            final last = page.last['id'] as String;
            if (after != null && compareId(last, after) <= 0) {
              throw const FormatException();
            }
            _cursor = last;
            if (after != null && page.length == 50) _again = true;
          }
        }
        issues[room] = '';
      } while (room == 0 && _again && !closed);
    } catch (e) {
      _error(e, room);
    } finally {
      loading[room] = false;
      _notify();
    }
  }

  Future<void> older() async {
    if (gettingOlder || !hasOlder || closed || demo) return;
    gettingOlder = true;
    _notify();
    try {
      final page = await api!.history(
        before: rooms.first.messages.first['id'] as String,
      );
      rooms.first.merge(page);
      hasOlder = page.length == 50;
    } catch (e) {
      _error(e, 0);
    } finally {
      gettingOlder = false;
      _notify();
    }
  }

  void cancel() {
    _cancel = true;
    api?.cancelAsk();
  }

  bool asking = false;
  // Keep the preview out of the server timeline and pagination cursors.
  ({String text, String? after})? _pending;
  bool get awaitingQuestion => _pending != null;

  String? get pendingText {
    final pending = _pending;
    if (pending == null) return null;
    // A lobby broadcast or history refresh may beat the question event.
    for (final row in rooms[sending!].messages.reversed) {
      if (pending.after != null && compareId(row['id'], pending.after!) <= 0) {
        break;
      }
      if (row['sender_id'] == user['id'] &&
          row['content']?['text'] == pending.text) {
        return null;
      }
    }
    return pending.text;
  }

  Future<void> submit(int room, String input, VoidCallback accepted) async {
    final text = input.trim();
    if (closed || expired || busy || text.isEmpty) return;
    final mention =
        room == 0 &&
        RegExp(r'^@ai(?:\s|$)', caseSensitive: false).hasMatch(text);
    final ai = room == 1 || mention;
    final prompt = mention ? text.substring(3).trim() : text;
    final max = ai ? 1000 : 2000;
    if (prompt.isEmpty || prompt.runes.length > max) {
      issues[room] = '请输入 1 至 $max 字';
      _notify();
      return;
    }
    sending = room;
    asking = ai;
    if (ai && !demo) {
      _pending = (
        text: mention ? '@AI $prompt' : prompt,
        after: rooms[room].messages.lastOrNull?['id'] as String?,
      );
    }
    issues[room] = '';
    _cancel = false;
    _notify();
    var saved = false;
    void confirm() {
      if (!closed && !saved) {
        _pending = null;
        saved = true;
        accepted();
      }
    }

    try {
      if (demo) {
        _sample(room, user['username'] as String, text, mine: true);
        confirm();
        if (ai) _sample(room, '助手', '演示已收到问题。当前未连接模型，不会生成真实回答。', ai: true);
      } else if (ai) {
        var done = false;
        await for (final event in api!.events(
          prompt: prompt,
          personal: room == 1,
        )) {
          if (_cancel || closed) return;
          switch (event.event) {
            case 'question':
              rooms[room].merge([event.data as Json]);
              confirm();
            case 'delta':
              partial += event.data as String;
            case 'done':
              rooms[room].merge([event.data as Json]);
              done = true;
              asking = false;
              confirm();
              partial = '';
            case 'error':
              throw ApiException(503, event.data.toString());
          }
          _notify();
        }
        if (!done && !_cancel) throw ApiException(503, '回复中断，请刷新确认');
      } else {
        rooms[room].merge([await api!.send(text)]);
        confirm();
      }
    } catch (e) {
      if (!_cancel) _error(e, room);
    } finally {
      _pending = null;
      sending = null;
      partial = '';
      asking = false;
      _notify();
      if (_cancel && !closed) unawaited(sync(room));
    }
  }

  @override
  void dispose() {
    closed = true;
    _poll?.cancel();
    _reconnect?.cancel();
    _feed?.cancel();
    api?.close();
    super.dispose();
  }
}
