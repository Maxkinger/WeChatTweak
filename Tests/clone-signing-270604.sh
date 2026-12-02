#!/bin/bash
set -euo pipefail

: "${WECHAT_270604_SOURCE:?Set WECHAT_270604_SOURCE to an original WeChat 270604 app}"
source_app="$WECHAT_270604_SOURCE"
tool="$(cd "$(dirname "$0")/.." && pwd)/.build/release/wechattweak"
workdir="$(mktemp -d /private/tmp/wechattweak-clone.XXXXXX)"
trap 'rm -rf "$workdir"' EXIT

test -d "$source_app"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$source_app/Contents/Info.plist")" = '270604'
/bin/cp -cR "$source_app" "$workdir/WeChat.app"
"$tool" clone --app "$workdir/WeChat.app" --number 2 >/dev/null

clone="$workdir/WeChat2.app"
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$clone/Contents/Info.plist")" = 'com.tencent.xinWeChat2'
/usr/bin/codesign --verify --deep --strict "$clone"
flags="$(/usr/bin/codesign -dv --verbose=4 "$clone" 2>&1)"
if [[ "$flags" == *'runtime)'* ]]; then
  echo 'Cloned app still has hardened runtime' >&2
  exit 1
fi
