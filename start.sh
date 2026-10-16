#!/usr/bin/env bash
# QCopy 客户端一键启动脚本（macOS 主机用；Windows 走 apps/qcopy_app/run.sh）。
#
# 用法:
#   ./start.sh                      # 引导依赖 + macOS debug 运行（带热重载）
#   ./start.sh release              # 构建 macOS release .app 并启动
#   ./start.sh android              # 构建 debug apk、安装到设备并拉起
#   ./start.sh android release      # 同上，release
#   ./start.sh --clean              # 先 flutter clean 再启动
#   ./start.sh --rebuild            # 跳过产物新鲜度判断，强制重新 pub get / bootstrap
#
# 环境变量:
#   FLUTTER_BIN  指定 flutter 可执行文件（默认 PATH，回退 ~/fvm/default/bin）
#   JAVA_HOME    Android Gradle 需要的 JDK（默认 /usr/libexec/java_home -v 17）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/apps/qcopy_app"

TARGET="macos"
MODE="debug"
CLEAN=0
FORCE_RESOLVE=0

usage() { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-1}"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    macos|android|windows) TARGET="$1" ;;
    debug|release) MODE="$1" ;;
    --clean) CLEAN=1 ;;
    --rebuild) FORCE_RESOLVE=1 ;;
    -h|--help) usage 0 ;;
    *) echo "未知参数: $1"; usage ;;
  esac
  shift
done

# ---------------------------------------------------------------------------
# 工具链
# ---------------------------------------------------------------------------
if [[ -n "${FLUTTER_BIN:-}" ]]; then
  :
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER_BIN="$(command -v flutter)"
elif [[ -x "$HOME/fvm/default/bin/flutter" ]]; then
  FLUTTER_BIN="$HOME/fvm/default/bin/flutter"
  export PATH="$HOME/fvm/default/bin:$PATH"
else
  echo "找不到 flutter——请安装 Flutter SDK 或设置 FLUTTER_BIN。"; exit 1
fi

MELOS_BIN="$(command -v melos 2>/dev/null || echo "${HOME}/.pub-cache/bin/melos")"
DART_BIN="$(command -v dart 2>/dev/null || echo "${HOME}/fvm/default/bin/dart")"

# ---------------------------------------------------------------------------
# 依赖引导：monorepo 用 melos 链接 packages/qcopy_sync 的 path 依赖。
# package_config.json 比任一 pubspec.yaml 新则视为已引导。
# ---------------------------------------------------------------------------
needs_resolve() {
  local cfg="$APP/.dart_tool/package_config.json"
  [[ "$FORCE_RESOLVE" == 1 ]] && return 0
  [[ -f "$cfg" ]] || return 0
  local f
  for f in "$APP/pubspec.yaml" "$ROOT/pubspec.yaml" "$ROOT/melos.yaml" \
           "$ROOT/packages/qcopy_sync/pubspec.yaml"; do
    [[ -f "$f" && "$f" -nt "$cfg" ]] && return 0
  done
  return 1
}

bootstrap() {
  echo ">> 解析依赖（melos bootstrap）"
  if [[ -x "$MELOS_BIN" ]]; then
    (cd "$ROOT" && "$MELOS_BIN" bootstrap)
  else
    echo "   未安装 melos（$MELOS_BIN），退化为逐个 pub get"
    (cd "$ROOT/packages/qcopy_sync" && "$DART_BIN" pub get)
    (cd "$APP" && "$FLUTTER_BIN" pub get)
  fi
}

if needs_resolve; then
  bootstrap
else
  echo ">> 依赖已是最新（如需强制刷新加 --rebuild）"
fi

if [[ "$CLEAN" == 1 ]]; then
  echo ">> flutter clean"
  (cd "$APP" && "$FLUTTER_BIN" clean)
  bootstrap
fi

cd "$APP"

# ---------------------------------------------------------------------------
# 分平台执行
# ---------------------------------------------------------------------------
android_jdk() {
  if [[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/java" ]]; then echo "$JAVA_HOME"; return 0; fi
  /usr/libexec/java_home -v 17 2>/dev/null || /usr/libexec/java_home -v 21 2>/dev/null || return 1
}

run_android() {
  local jdk apk
  jdk=$(android_jdk) || { echo "未找到 JDK 17/21（Gradle 需要）——请设置 JAVA_HOME"; exit 1; }
  echo ">> Android $MODE 构建（JDK: $jdk）"
  "$FLUTTER_BIN" build apk "--$MODE"
  apk="build/app/outputs/flutter-apk/app-$MODE.apk"
  [[ -f "$apk" ]] || { echo "找不到产物 $apk"; exit 1; }
  echo ">> 安装 $apk"
  adb install -r "$apk"
  echo ">> 启动 dev.qcopy.qcopy_app"
  adb shell am start -n "dev.qcopy.qcopy_app/.MainActivity"
}

case "$TARGET" in
  macos)
    if [[ "$(uname -s)" != "Darwin" ]]; then echo "macOS 目标需要在 macOS 主机执行。"; exit 1; fi
    # 配对第 5 步的 SPAKE2 由 Rust 垫片提供（native/qcopy_spake2），缺就先建。
    shim="$APP/native/macos/libqcopy_spake2.dylib"
    if [[ ! -f "$shim" ]]; then
      echo ">> 未找到 SPAKE2 垫片，构建中"
      bash "$APP/tool/build_spake2.sh"
    fi

    if [[ "$MODE" == "release" ]]; then
      "$FLUTTER_BIN" build macos --release
      app=$(ls -d build/macos/Build/Products/Release/*.app 2>/dev/null | head -1)
      [[ -n "$app" ]] || { echo "未找到 release .app 产物"; exit 1; }
      # 塞进 bundle：Dart 侧按 Contents/Frameworks 顺序搜索垫片。
      mkdir -p "$app/Contents/Frameworks"
      cp "$shim" "$app/Contents/Frameworks/"
      echo ">> 启动 $app"
      open "$app"
    else
      exec "$FLUTTER_BIN" run -d macos "--dart-define=QCOPY_SPAKE2_PATH=$shim"
    fi
    ;;

  android)
    run_android
    ;;

  windows)
    echo "Windows 目标请在 Windows 主机执行: apps/qcopy_app/run.sh windows $MODE"
    ;;

  *)
    usage
    ;;
esac
