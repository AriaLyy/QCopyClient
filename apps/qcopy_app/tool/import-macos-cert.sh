#!/usr/bin/env bash
# 在新 macOS 构建机上恢复 certs/macos 的自签代码签名身份:
# 独立钥匙串 + codeSign 信任(不改 login 钥匙串,package.sh 构建时临时挂搜索列表)。
set -euo pipefail

cd "$(dirname "$0")/.."

[ -f certs/credentials.env ] || {
  echo "缺 certs/credentials.env(应从原构建机拷贝整个 certs/)" >&2
  exit 1
}
# shellcheck disable=SC1091
. ./certs/credentials.env

KC="$PWD/certs/macos/qcopy-codesign.keychain-db"
P12="$PWD/certs/macos/qcopy-codesign.p12"
CRT="$PWD/certs/macos/qcopy-codesign.crt"
[ -f "$P12" ] && [ -f "$CRT" ] || { echo "缺 certs/macos/qcopy-codesign.p12/.crt" >&2; exit 1; }
[ -n "${MACOS_KEYCHAIN_PASSWORD:-}" ] && [ -n "${MACOS_P12_PASSWORD:-}" ] ||
  { echo "certs/credentials.env 缺 MACOS_KEYCHAIN_PASSWORD / MACOS_P12_PASSWORD" >&2; exit 1; }

if security find-identity -v -p codesigning "$KC" 2>/dev/null | grep -q "QCopy Self-Signed"; then
  echo "已存在可用身份: QCopy Self-Signed"
  exit 0
fi

security delete-keychain "$KC" 2>/dev/null || true
security create-keychain -p "$MACOS_KEYCHAIN_PASSWORD" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$MACOS_KEYCHAIN_PASSWORD" "$KC"
security import "$P12" -k "$KC" -P "$MACOS_P12_PASSWORD" \
  -T /usr/bin/codesign -T /usr/bin/security >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: \
  -s -k "$MACOS_KEYCHAIN_PASSWORD" "$KC" >/dev/null
# 自签证书默认不受信任,codesign 不认;只为 codeSign 策略信任它。
security add-trusted-cert -r trustRoot -p codeSign -k "$KC" "$CRT"

security find-identity -v -p codesigning "$KC"
echo "已恢复: QCopy Self-Signed"
