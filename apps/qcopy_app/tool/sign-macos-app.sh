#!/bin/sh
# fastforge hook-pre:把构建出的 .app 裁成单架构(QCOPY_THIN_ARCH)并用自签身份重签。
# Flutter 的 macOS release 默认输出 universal;裁剪后原签名失效,必须重签。
set -eu

identity="${QCOPY_MACOS_IDENTITY:-QCopy Self-Signed}"
thin="${QCOPY_THIN_ARCH:-}"
[ -n "${BUILD_OUTPUT_DIRECTORY:-}" ] || exit 0

has_identity() {
  /usr/bin/security find-identity -v -p codesigning 2>/dev/null | grep -q "$identity"
}

for app in "$BUILD_OUTPUT_DIRECTORY"/*.app; do
  [ -d "$app" ] || continue
  if [ -n "$thin" ]; then
    # ditto 的 Intel 架构名是 x86_64(发布命名用 x64)
    case "$thin" in
      x64) ditto_arch=x86_64 ;;
      *)   ditto_arch="$thin" ;;
    esac
    snap="${QCOPY_UNIVERSAL_SNAPSHOT:-}"
    if [ -n "$snap" ]; then
      # 首轮从 universal 建快照;之后每轮从快照裁剪——增量构建不会恢复
      # 上一轮裁掉的 runner,原地裁会让第二轮 ditto 丢掉单架构文件。
      if [ ! -d "$snap" ]; then
        mkdir -p "$(dirname "$snap")"
        rm -rf "$snap"
        /usr/bin/ditto "$app" "$snap"
      fi
      rm -rf "$app"
      /usr/bin/ditto --arch "$ditto_arch" "$snap" "$app"
    else
      tmp="${app%.app}.thin-$thin.app"
      rm -rf "$tmp"
      /usr/bin/ditto --arch "$ditto_arch" "$app" "$tmp"
      rm -rf "$app"
      mv "$tmp" "$app"
    fi
  fi
  if has_identity; then
    /usr/bin/codesign --force --deep --sign "$identity" "$app"
  else
    # ${identity} 必须带花括号:macOS runner 的 POSIX locale 下,$identity」 的
    # 多字节引号会被并进变量名,set -u 直接 unbound 变量杀掉整个 hook(2026-11-28 CI 实录)
    echo "QCopy: 未找到代码签名身份「${identity}」,改用 ad-hoc 重签" >&2
    /usr/bin/codesign --force --deep --sign - "$app"
  fi
done
