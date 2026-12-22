#!/bin/bash
# iOS アプリ Listening を組み立てて iPhone・iPad に入れる。ダブルクリックで使う。
#
# 組み立ての作業場所は、この Mac のデスクトップの「Claude」フォルダの中の、このプロジェクトのフォルダ:
#   ~/Desktop/Claude/podcastdrive/iOS
#   （ソースの写し・Xcode のプロジェクト・組み立ての途中のもの・Listening.ipa）
#
# 1. ソース（ios/ と、共通の app/material.js・app/subtitle.js）を作業場所へ写す
# 2. Xcode のプロジェクトを作る（XcodeGen。なければ Homebrew で入れる）
# 3. 組み立てて Listening.ipa を作る（署名なし）
# 4. Sideloadly を開く → iPhone か iPad をつないで、Listening.ipa を入れる（Apple ID で署名される）
SRC="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
# 「._」で始まる付属ファイルを作らない（ipa に入ると署名で失敗するため）
export COPYFILE_DISABLE=1
# xcode-select がコマンドラインツールを指しているときも、Xcode を使う
if ! xcodebuild -version >/dev/null 2>&1 && [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
stop() { echo; echo "$1"; echo; read -r -p "Press Return to close." _; exit 1; }

xcodebuild -version >/dev/null 2>&1 || stop "Xcode is needed."
command -v xcodegen >/dev/null || { command -v brew >/dev/null || stop "Homebrew is needed (https://brew.sh)."; brew install xcodegen || stop "Could not install XcodeGen."; }

# 作業場所: デスクトップの Claude フォルダ → このプロジェクトのフォルダ（podcastdrive）→ iOS
WORK="$HOME/Desktop/Claude/podcastdrive/iOS"
mkdir -p "$WORK" || stop "Could not make $WORK."
echo "Project folder: $WORK"

echo "Copying the sources…"
rsync -a --delete --exclude '._*' --exclude '.DS_Store' --exclude '*.xcodeproj' --exclude build --exclude Payload --exclude '*.ipa' --exclude build.log \
  "$SRC/ios/" "$WORK/ios/" || stop "Could not copy the sources."
mkdir -p "$WORK/app" && cp "$SRC/app/material.js" "$SRC/app/subtitle.js" "$WORK/app/" || stop "Could not copy the sources."

cd "$WORK/ios" || exit 1
echo "Making the Xcode project…"
xcodegen generate --quiet || stop "Could not make the Xcode project."

echo "Building (a few minutes)…"
rm -rf Payload Listening.ipa
xcodebuild -project Listening.xcodeproj -scheme Listening -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath "$WORK/build" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build > "$WORK/build.log" 2>&1 \
  || { grep -E "error:" "$WORK/build.log" | head -20; stop "The build failed. See $WORK/build.log."; }

mkdir Payload && cp -R "$WORK/build/Build/Products/Release-iphoneos/Listening.app" Payload/ \
  && find Payload -name '._*' -delete \
  && zip -qry -X "$WORK/Listening.ipa" Payload -x '*/._*' '*/.DS_Store' && rm -rf Payload
echo
echo "Made: $WORK/Listening.ipa"
echo "Connect your iPhone or iPad, then drop Listening.ipa onto Sideloadly and press Start. Do it once for each device."
open -R "$WORK/Listening.ipa"
open -a Sideloadly 2>/dev/null || true
read -r -p "Press Return to close." _
