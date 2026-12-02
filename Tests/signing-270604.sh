#!/bin/bash
set -euo pipefail

: "${WECHAT_270604_SOURCE:?Set WECHAT_270604_SOURCE to an original WeChat 270604 app}"
source_app="$WECHAT_270604_SOURCE"
tool="$(cd "$(dirname "$0")/.." && pwd)/.build/release/wechattweak"
config="$(cd "$(dirname "$0")/.." && pwd)/config.json"
workdir="$(mktemp -d /private/tmp/wechattweak-signing.XXXXXX)"
trap 'rm -rf "$workdir"' EXIT

test -d "$source_app"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$source_app/Contents/Info.plist")" = '270604'
/bin/cp -cR "$source_app" "$workdir/WeChat.app"
"$tool" patch --app "$workdir/WeChat.app" --config "$config" >/dev/null

binary="$workdir/WeChat.app/Contents/Resources/wechat.dylib"
/usr/bin/codesign --verify "$binary"
/usr/bin/codesign --verify --deep --strict "$workdir/WeChat.app"
flags="$(/usr/bin/codesign -dv --verbose=4 "$workdir/WeChat.app" 2>&1)"
if [[ "$flags" == *'runtime)'* ]]; then
  echo 'Patched app still has hardened runtime' >&2
  exit 1
fi
