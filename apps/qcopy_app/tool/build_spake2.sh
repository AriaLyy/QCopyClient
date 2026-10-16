#!/usr/bin/env bash
# 构建 SPAKE2 FFI 垫片（native/qcopy_spake2）并把产物放到 Dart 侧会搜索的目录。
#
# 用法:
#   tool/build_spake2.sh            # release 构建并打印产物绝对路径
#   tool/build_spake2.sh --debug    # debug 构建（快，仅本地联调）
#   tool/build_spake2.sh --test     # 只跑 Rust 侧互操作测试
#
# 为什么需要它：配对第 5 步的 SPAKE2 必须和 hub 的 Rust `spake2` crate 字节兼容
# （群运算、点编码、transcript），所以客户端直接复用同一个 crate。
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$APP_DIR/../.." && pwd)"
CRATE="$ROOT/native/qcopy_spake2"

PROFILE="release"
RUN_TESTS=0
for arg in "$@"; do
  case "$arg" in
    --debug) PROFILE="debug" ;;
    --test) RUN_TESTS=1 ;;
    *) echo "未知参数: $arg"; exit 1 ;;
  esac
done

if ! command -v cargo >/dev/null 2>&1; then
  echo "找不到 cargo —— 需要 Rust 工具链（brew install rustup && rustup toolchain install stable）"
  exit 1
fi

if [[ "$RUN_TESTS" == 1 ]]; then
  (cd "$CRATE" && cargo test)
  exit 0
fi

echo ">> cargo build --$PROFILE ($CRATE)"
(cd "$CRATE" && cargo build "--$PROFILE")

case "$(uname -s)" in
  Darwin) platform="macos"; lib="libqcopy_spake2.dylib" ;;
  Linux)  platform="linux";  lib="libqcopy_spake2.so" ;;
  *)      platform="windows"; lib="qcopy_spake2.dll" ;;
esac

dest="$APP_DIR/native/$platform"
mkdir -p "$dest"
cp "$CRATE/target/$PROFILE/$lib" "$dest/$lib"
echo ">> 垫片已就位: $dest/$lib"
