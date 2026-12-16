#!/bin/bash
# iOS アプリ Listening を、この Mac で組み立てて iPhone・iPad に入れる。ダブルクリックで使う。
#
# 1. Xcode のプロジェクトを作る（XcodeGen。なければ Homebrew で入れる）
# 2. 組み立てて Listening.ipa を作る（署名なし）
# 3. Sideloadly を開く → iPhone か iPad をつないで、Listening.ipa を入れる（Apple ID で署名される）
cd "$(dirname "$0")" || exit 1
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
stop() { echo; echo "$1"; echo; read -r -p "Press Return to close." _; exit 1; }

command -v xcodebuild >/dev/null || stop "Xcode is needed."
command -v xcodegen >/dev/null || { command -v brew >/dev/null || stop "Homebrew is needed (https://brew.sh)."; brew install xcodegen || stop "Could not install XcodeGen."; }

echo "Making the Xcode project…"
xcodegen generate --quiet || stop "Could not make the Xcode project."

echo "Building (a few minutes)…"
rm -rf build Payload Listening.ipa
xcodebuild -project Listening.xcodeproj -scheme Listening -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build > build.log 2>&1 \
  || { grep -E "error:" build.log | head -20; stop "The build failed. See build.log."; }

mkdir Payload && cp -R build/Build/Products/Release-iphoneos/Listening.app Payload/ && zip -qry Listening.ipa Payload && rm -rf Payload
echo
echo "Made: $(pwd)/Listening.ipa"
echo "Connect your iPhone or iPad, then drop Listening.ipa onto Sideloadly and press Start. Do it once for each device."
open -R Listening.ipa
open -a Sideloadly 2>/dev/null || true
read -r -p "Press Return to close." _
