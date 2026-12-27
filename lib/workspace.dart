import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'session.dart';
import 'style.dart';
import 'api.dart';

const titles = ['公共聊天室', '私人助手'];
const icons = [Icons.forum_outlined, Icons.auto_awesome_outlined];

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.session, required this.onLogout});
  final Session session;
  final VoidCallback onLogout;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      s.sync(0);
      if (room == 1) s.sync(1);
    }
  }

  Session get s => widget.session;
  int room = 0;
  final drafts = [TextEditingController(), TextEditingController()];
  final scroll = [ScrollController(), ScrollController()];
  final focus = FocusNode();
  void change(int next) {
    if (room == next) return;
    setState(() => room = next);
    s.sync(next);
  }

  Future<void> send() async {
    if (s.busy) return;
    final index = room;
    final draft = drafts[index];
    final original = draft.value;
    var accepted = false;
    var previewed = false;
    void clearAndScroll() {
      if (draft.text == original.text) draft.clear();
      if (scroll[index].hasClients) scroll[index].jumpTo(0);
    }

    final request = s.submit(index, original.text, () {
      accepted = true;
      if (mounted && !previewed) clearAndScroll();
    });
    previewed = s.awaitingQuestion;
    if (previewed) clearAndScroll();
    focus.requestFocus();
    await request;
    if (mounted && previewed && !accepted && draft.text.isEmpty) {
      draft.value = original;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final c in drafts) {
      c.dispose();
    }
    for (final c in scroll) {
      c.dispose();
    }
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Scaffold(
        bottomNavigationBar: wide || MediaQuery.viewInsetsOf(context).bottom > 0
            ? null
            : NavigationBar(
                selectedIndex: room,
                onDestinationSelected: change,
                height: 66,
                backgroundColor: paper,
                destinations: [
                  for (var i = 0; i < 2; i++)
                    NavigationDestination(
                      icon: Icon(icons[i]),
                      label: titles[i],
                    ),
                ],
              ),
        body: SafeArea(
          child: Row(
            children: [
              if (wide) sidebar(),
              Expanded(
                child: Column(
                  children: [
                    header(wide),
                    if (s.loading[room])
                      const LinearProgressIndicator(minHeight: 2)
                    else
                      const Divider(height: 1),
                    if (s.issues[room].isNotEmpty)
                      Container(
                        color: const Color(0xfffff1da),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        width: double.infinity,
                        child: Text(
                          s.issues[room],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    Expanded(child: messages(wide)),
                    composer(wide),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget sidebar() => Container(
    width: 246,
    color: paper,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(10, 10, 0, 22),
          child: Brand(),
        ),
        Expanded(
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  '会话',
                  style: TextStyle(fontWeight: FontWeight.w600, color: muted),
                ),
              ),
              for (var i = 0; i < 2; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: i == room
                        ? const Color(0xffd9f1e7)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(13),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                      selected: i == room,
                      onTap: () => change(i),
                      leading: Icon(icons[i]),
                      title: Text(
                        titles[i],
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: s.sending == i
                          ? const Icon(Icons.more_horiz)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          leading: const CircleAvatar(
            radius: 17,
            backgroundColor: accent,
            child: Icon(Icons.person_outline, color: Colors.white, size: 19),
          ),
          title: Text(
            s.user['username'].toString(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: logout(),
        ),
      ],
    ),
  );

  Widget logout() => IconButton(
    onPressed: widget.onLogout,
    tooltip: '退出登录',
    icon: const Icon(Icons.logout_rounded, size: 20),
  );
  Widget header(bool wide) => Padding(
    padding: EdgeInsets.fromLTRB(wide ? 28 : 16, 13, 10, 13),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titles[room],
                style: const TextStyle(
                  color: ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: s.demo || !s.online
                          ? Colors.orange
                          : const Color(0xff21a87a),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      s.demo
                          ? '离线体验 · 退出后清空'
                          : room == 1
                          ? '私人会话 · 不发到大厅'
                          : s.online
                          ? '在线 · 所有人可见'
                          : '正在重连…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (!s.demo)
          IconButton(
            tooltip: '刷新记录',
            onPressed: () => s.sync(room),
            icon: const Icon(Icons.refresh_rounded),
          ),
        if (!wide) logout(),
      ],
    ),
  );

  Widget messages(bool wide) {
    final rows = s.rooms[room].messages;
    final active = s.asking && room == s.sending;
    final pending = active ? s.pendingText : null;
    final streaming = active && !s.awaitingQuestion;
    final extra = streaming || pending != null ? 1 : 0;
    final older = room == 0 && s.hasOlder;
    if (rows.isEmpty && extra == 0) {
      return Center(
        child: Text(
          s.loading[room]
              ? '加载中…'
              : room == 0
              ? '发出第一条消息'
              : '有什么想问的？',
          style: const TextStyle(color: muted),
        ),
      );
    }
    return ListView.builder(
      key: PageStorageKey(room),
      controller: scroll[room],
      reverse: true,
      padding: EdgeInsets.symmetric(vertical: 16, horizontal: wide ? 28 : 12),
      itemCount: rows.length + extra + (older ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == 0 && pending != null) {
          return Bubble({
            'content': {'text': pending},
          }, true);
        }
        if (streaming && i == 0) {
          return Bubble({
            'content': {
              'text': s.partial.isEmpty ? '正在思考…' : s.partial,
              'assistant': true,
            },
          }, false);
        }
        final k = rows.length - 1 - i + extra;
        if (k < 0) {
          return Center(
            child: TextButton(
              onPressed: s.gettingOlder ? null : s.older,
              child: Text(s.gettingOlder ? '正在加载…' : '加载更早的消息'),
            ),
          );
        }
        final row = rows[k];
        return Bubble(
          row,
          row['sender_id'] == s.user['id'],
          key: ValueKey(row['id']),
        );
      },
    );
  }

  Widget composer(bool wide) {
    final stopping = s.asking && s.sending == room;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        wide ? 26 : 10,
        6,
        wide ? 26 : 10,
        wide ? 22 : 10,
      ),
      child: Column(
        children: [
          if (s.busy && s.sending != room)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => change(s.sending!),
                child: Text('返回${titles[s.sending!]}查看进度'),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Focus(
                  onKeyEvent: (node, event) {
                    if (event.logicalKey != LogicalKeyboardKey.enter ||
                        HardwareKeyboard.instance.isShiftPressed ||
                        !drafts[room].value.composing.isCollapsed) {
                      return KeyEventResult.ignored;
                    }
                    if (event is KeyDownEvent) send();
                    return KeyEventResult.handled;
                  },
                  child: TextField(
                    key: const Key('composer'),
                    focusNode: focus,
                    controller: drafts[room],
                    minLines: 1,
                    maxLines: wide ? 6 : 3,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: room == 0 ? '发消息，或 @AI 提问' : '给私人助手发消息',
                      hintStyle: const TextStyle(fontSize: 14, color: muted),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox.square(
                dimension: 48,
                child: IconButton.filled(
                  tooltip: stopping ? '停止接收' : '发送',
                  onPressed: stopping
                      ? s.cancel
                      : s.busy
                      ? null
                      : send,
                  icon: Icon(
                    stopping ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class Bubble extends StatelessWidget {
  const Bubble(this.message, this.mine, {super.key});
  final Json message;
  final bool mine;
  String stamp(int milliseconds) {
    final t = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    String two(int n) => n.toString().padLeft(2, '0');
    final day = DateUtils.isSameDay(t, DateTime.now())
        ? ''
        : '${t.month}月${t.day}日 ';
    return '$day${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final content = message['content'];
    final ai = content is Json && content['assistant'] == true;
    final right = mine && !ai;
    final name = ai
        ? '本地助手'
        : right
        ? '我'
        : message['sender_name']?.toString() ?? '用户';
    final text = content is Json
        ? content['text']?.toString() ?? ''
        : content.toString();
    final time = message['timestamp'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        mainAxisAlignment: right
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!right) ...[
            CircleAvatar(
              radius: 17,
              backgroundColor: ai
                  ? const Color(0xffd6f4e7)
                  : const Color(0xffebeff6),
              child: ai
                  ? const Icon(
                      Icons.auto_awesome_rounded,
                      color: accent,
                      size: 17,
                    )
                  : Text(
                      name.isEmpty ? '?' : name.characters.first,
                      style: const TextStyle(color: ink, fontSize: 14),
                    ),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: (MediaQuery.sizeOf(context).width * .74).clamp(
                  160,
                  650,
                ),
              ),
              child: Column(
                crossAxisAlignment: right
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  Text(
                    '$name   ${time is int ? stamp(time) : ""}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: right
                          ? accent
                          : ai
                          ? const Color(0xffebf8f2)
                          : paper,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(right ? 16 : 4),
                        topRight: Radius.circular(right ? 4 : 16),
                        bottomLeft: const Radius.circular(16),
                        bottomRight: const Radius.circular(16),
                      ),
                    ),
                    child: SelectionArea(
                      child: Text(
                        text,
                        style: TextStyle(
                          color: right ? Colors.white : ink,
                          fontSize: 15,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
