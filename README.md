# IM

Flutter 原生客户端，连接既有的 Rust / Salvo 服务。账号、消息持久化、权限和本地模型由服务端管理。本仓库保留独立的客户端开发与打包流程。

## 立即体验

Windows 发布包请完整解压，保留同目录的 DLL 和 data 文件夹，运行 `im_flutter_client.exe`。登录页的「离线体验」使用内存里的示例数据，退出即清空。演示助手仅返回示例提示。

真实聊天请填写 Rust 服务根地址，默认 `http://127.0.0.1:8008`。本机回环以外只允许 HTTPS，地址不带路径、查询参数或账号信息。手机的回环地址指手机本身。通过反向代理部署时，需保留 Bearer 请求头和 SSE 流式传输，避免缓冲事件。

- 在公共聊天室直接发文字，或输入 `@AI 问题`。公开提问和回答对聊天室里的其他用户可见。
- 私人助手的记录存放在服务端，按账号隔离。客户端可查看最近 50 条。点击停止按钮会停止接收，已经保存的问题仍可能留在历史里。
- 两个会话的草稿各自保存。电脑上按 Enter 发送，Shift + Enter 换行。触屏可点发送按钮。发送失败时保留草稿。网络超时后先刷新确认送达情况，再决定是否重发。
- 登录令牌只保存在进程内。退出会话后释放连接和草稿，重新打开需登录。暂未接入系统后台推送、托盘或离线消息持久化。

## 开发

实测 Flutter 3.50.4 stable 和 Dart 3.14.4。依赖锁定文件使用 pub.flutter-io.cn 镜像。在相同环境下可直接执行以下命令。

```sh
flutter pub get
flutter analyze
flutter test
flutter run -d windows --dart-define=IM_SERVER=http://127.0.0.1:8008
```

| 目标 | 构建方式 | 本次验证 |
|---|---|---|
| Windows x64 | `flutter build windows --release` | 发布包解压后在独立桌面启动、首帧显示和正常退出 |
| 统信 UOS / Linux | 在具备对应架构 Flutter 工具链的主机上运行 `bash tool/build-linux.sh` | 脚本语法和非 Linux 拦截通过，目标系统未实测 |
| Android | 配好 Android SDK 与 JDK 后执行 `flutter build apk --debug` | 已编译 ARM64 AOT 代码和 Flutter 资源，未打 APK，未装机 |
| macOS | 在 macOS 上执行 `flutter build macos --release` | 已生成工程并配置网络客户端权限，未编译 |
| iOS | 在 macOS 上执行 `flutter build ios --no-codesign` | 已生成工程，未编译或签名 |

统信 UOS 先核对 `uname -m`，脚本处理 x86_64 和 aarch64。需要 GTK 3 开发文件、CMake、Ninja、Clang、pkg-config 和目标架构匹配的 Flutter SDK。构建后还需在实际 UOS 版本验证系统库、图形驱动、中文字体和输入法。发布前请确认应用标识与签名。此仓库不含签名密钥。

## 协议与测试

客户端按原前端 `36a0dba` 和 Rust 后端 `e4e1a17` 的本地助手分支适配。直接访问后端根路径，无需原 Web 前端的代理。模型和数据库都不随客户端分发。

| 文件 | 职责 |
|---|---|
| `lib/main.dart` | 连接、注册登录、退出和过期处理 |
| `lib/workspace.dart`、`lib/style.dart` | 宽屏侧栏、窄屏导航、消息和输入区 |
| `lib/session.dart` | 按十进制消息 ID 排序去重，从历史游标追补缺口，断线重连，回到前台时同步 |
| `lib/api.dart` | 认证、历史、发送和独立 SSE 连接，支持中文跨块解码 |

`flutter test` 使用回环 HTTP 服务、内存会话和组件测试，不需要业务库。另提供 `dart run tool/smoke.dart PORT --disposable`，只用于本机独占的临时 IM 服务。将 PORT 换成实际端口。该命令会创建两个账号，发送公开测试消息，并分别调用私人和公开助手。测试后由临时环境负责销毁数据。禁止指向日常使用的数据库或服务。

2026-12-26 的联调基于隔离后端副本，用进程内广播替代 Redis，跳过 Docker 管理，使用临时 PostgreSQL 16.2 与本地缓存的 Qwen 模型。验证了两账号注册、登录、身份信息、实时中文消息、前后翻页、私人问答流与账号隔离、公开问答广播和历史。未覆盖 Redis 多实例、TiDB、生产反向代理或真实终端网络。
