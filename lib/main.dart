import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'session.dart';
import 'workspace.dart';
import 'style.dart';

void main() => runApp(const ImApp());

class ImApp extends StatelessWidget {
  const ImApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'IM',
    debugShowCheckedModeBanner: false,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    locale: const Locale('zh', 'CN'),
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: Colors.white,
      fontFamily: switch (defaultTargetPlatform) {
        TargetPlatform.windows => 'Microsoft YaHei UI',
        TargetPlatform.linux => 'Noto Sans CJK SC',
        _ => null,
      },
      fontFamilyFallback: const [
        'Microsoft YaHei UI',
        'Noto Sans CJK SC',
        'PingFang SC',
      ],
      colorScheme: ColorScheme.fromSeed(seedColor: accent).copyWith(
        primary: accent,
        onPrimary: Colors.white,
        onSurface: ink,
        surface: Colors.white,
        outlineVariant: edge,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: paper,
        prefixIconColor: muted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    ),
    home: const Gateway(),
  );
}

class Gateway extends StatefulWidget {
  const Gateway({super.key});
  @override
  State<Gateway> createState() => _GatewayState();
}

class _GatewayState extends State<Gateway> {
  final address = TextEditingController(
    text: const String.fromEnvironment(
      'IM_SERVER',
      defaultValue: 'http://127.0.0.1:8008',
    ),
  );
  final username = TextEditingController(), password = TextEditingController();
  bool register = false, busy = false, hidden = true;
  String error = '';
  Session? session;
  ImApi? pending;
  void enter(Session value) {
    password.clear();
    error = '';
    register = false;
    value.addListener(checkAuth);
    setState(() => session = value);
    value.start();
  }

  void checkAuth() {
    if (session?.expired == true) {
      final current = session;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && session == current) logout(expired: true);
      });
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  void logout({bool expired = false}) {
    session?.dispose();
    setState(() {
      session = null;
      hidden = true;
      error = expired ? '登录已过期，请重新登录' : '';
    });
  }

  Future<void> submit() async {
    if (busy) return;
    final name = username.text.trim(), pass = password.text;
    if (name.isEmpty || pass.trim().isEmpty) {
      setState(() => error = '请填写用户名和密码');
      return;
    }
    if (name.runes.length > 50 || utf8.encode(pass).length > 72) {
      setState(() => error = '用户名限 50 字，密码限 72 字节');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final client = ImApi(address.text.trim());
      pending = client;
      final user = await client.login(name, pass, register: register);
      if (!mounted) return;
      pending = null;
      enter(Session(client, user));
    } catch (e) {
      pending?.close();
      pending = null;
      if (mounted) {
        setState(
          () => error = e is ArgumentError || e is FormatException
              ? '请填写有效地址，远程服务需使用 HTTPS'
              : friendly(e),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    pending?.close();
    session?.dispose();
    username.dispose();
    password.dispose();
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (session != null) return Workspace(session: session!, onLogout: logout);
    final wide = MediaQuery.sizeOf(context).width >= 850;
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Expanded(
                flex: 10,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xff103635), Color(0xff0c5e52)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, c) => Stack(
                      children: [
                        Positioned(
                          right: -130,
                          bottom: -150,
                          child: CustomPaint(
                            size: const Size.square(550),
                            painter: Orbit(),
                          ),
                        ),
                        const Positioned(
                          top: 40,
                          left: 40,
                          child: Brand(light: true),
                        ),
                        if (c.maxHeight > 350)
                          const Align(
                            alignment: Alignment(-.45, -.1),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '加入讨论，\n也留一点独处。',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 36,
                                    fontWeight: FontWeight.w700,
                                    height: 1.45,
                                  ),
                                ),
                                SizedBox(height: 24),
                                Text(
                                  '公共聊天室   /   私人助手',
                                  style: TextStyle(
                                    color: Color(0xffb6e7d9),
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(
              flex: 12,
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 376),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!wide) ...[
                          const Brand(),
                          const SizedBox(height: 32),
                        ],
                        Text(
                          register ? '创建账号' : '欢迎回来',
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '连接你的 IM 服务器',
                          style: TextStyle(color: muted),
                        ),
                        const SizedBox(height: 26),
                        TextField(
                          controller: address,
                          enabled: !busy,
                          autocorrect: false,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: '服务地址',
                            prefixIcon: Icon(Icons.dns_outlined),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: username,
                          enabled: !busy,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: '用户名',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: password,
                          enabled: !busy,
                          obscureText: hidden,
                          autocorrect: false,
                          enableSuggestions: false,
                          onSubmitted: (_) => submit(),
                          decoration: InputDecoration(
                            labelText: '密码',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: hidden ? '显示密码' : '隐藏密码',
                              onPressed: () => setState(() => hidden = !hidden),
                              icon: Icon(
                                hidden
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                        ),
                        if (error.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: busy ? null : submit,
                          child: Text(
                            busy
                                ? '正在连接…'
                                : register
                                ? '注册并登录'
                                : '登录',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => setState(() {
                                      register = !register;
                                      error = '';
                                    }),
                              child: Text(register ? '返回登录' : '注册账号'),
                            ),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => enter(
                                      Session(null, {
                                        'id': 'me',
                                        'username': '体验用户',
                                      }),
                                    ),
                              child: const Text('离线体验'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Orbit extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (var i = 1; i <= 9; i++) {
      canvas.drawCircle(
        center,
        i * 29,
        Paint()
          ..color = const Color(0x304ee9bd)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );
    }
    for (final p in [
      const Offset(0, -174),
      const Offset(-232, 0),
      const Offset(-116, -87),
    ]) {
      canvas.drawCircle(
        center + p,
        6,
        Paint()..color = const Color(0xffa7f1cb),
      );
    }
  }

  @override
  bool shouldRepaint(Orbit oldDelegate) => false;
}
