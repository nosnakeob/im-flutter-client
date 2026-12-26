#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Linux ]]; then
  echo "请在目标 Linux 架构上构建。" >&2
  exit 2
fi
case "$(uname -m)" in
  x86_64) arch=x64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) echo "此脚本只验证 x86_64 和 ARM64，请先确认工具链兼容性。" >&2; exit 2 ;;
esac
for tool in flutter cmake ninja clang++ pkg-config tar; do
  command -v "$tool" >/dev/null || { echo "缺少 $tool" >&2; exit 2; }
done
pkg-config --exists gtk+-3.0 || { echo "缺少 GTK 3 开发文件" >&2; exit 2; }
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build linux --release --no-pub
folder="build/linux/$arch/release/bundle"
test -x "$folder/im_flutter_client"
archive="build/IM-Linux-$arch-$(date +%Y%m%d).tar.gz"
tar -czf "$archive" -C "$folder" .
echo "已生成 $archive，请在目标桌面验证中文输入、显示和连接。"
