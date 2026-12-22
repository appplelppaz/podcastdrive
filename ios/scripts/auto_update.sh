#!/bin/bash
# Listening を iPhone・iPad に自動で入れ直す（Mac の launchd から6時間ごとと、ログインのときに動く）
#
# - Mac の中の写し（~/Library/Application Support/ListeningAuto/repo）を GitHub から最新にする
#   （macOS は、裏で動く仕事にデスクトップを読ませないため、Mac の Application Support の中で動く）
# - 新しい変更があるか、前に入れてから3日たっていたら、Xcode に登録した Apple ID で署名して組み立てる
#   （無料の Apple ID のアプリは7日で開かなくなるので、その前に入れ直す）
# - つながっている iPhone・iPad（ケーブルか、同じ Wi-Fi）すべてに入れる
#
# 記録は ~/Library/Application Support/ListeningAuto/auto.log、組み立ての途中のものは ~/Library/Caches/ListeningAuto
#
# 手で動かすとき:   bash ~/Library/Application\ Support/ListeningAuto/auto_update.sh --force
set -u
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
export COPYFILE_DISABLE=1

BASE="$HOME/Library/Application Support/ListeningAuto"
REPO="$BASE/repo"
STATE="$BASE"                           # 端末ごとに入れた版
CACHE="$HOME/Library/Caches/ListeningAuto"
URL=https://github.com/appplelppaz/podcastdrive.git
BRANCHES="claude/keen-bardeen-djryd1 main"  # 先に見つかった枝を使う（PR がマージされて枝が消えたら main）
TEAM=88PR8N558R                       # Xcode と Sideloadly に登録した Apple ID のチーム
BUNDLE=com.appplelppaz.listening.$TEAM # Sideloadly で入れたものと同じ名前（上書きされ、エピソードは残る）
MAX_AGE=$((3 * 24 * 3600))
FORCE=0; [ "${1:-}" = "--force" ] && FORCE=1

mkdir -p "$BASE" "$CACHE"
exec >> "$BASE/auto.log" 2>&1
echo "== $(date '+%Y-%m-%d %H:%M:%S')"

[ -d "$REPO/.git" ] || git clone -q "$URL" "$REPO" || { echo "git: could not clone"; exit 1; }
cd "$REPO" || exit 1
branch=""
for b in $BRANCHES; do
  if git fetch -q origin "$b" 2>/dev/null; then branch=$b; break; fi
done
[ -n "$branch" ] || { echo "git: could not reach GitHub; will try again next time"; exit 0; }
git checkout -q -B "$branch" "origin/$branch" || { echo "git: could not check out $branch"; exit 1; }
# 次の回は、いちばん新しいこの台本で動く
cp ios/scripts/auto_update.sh "$BASE/auto_update.sh.new" && mv "$BASE/auto_update.sh.new" "$BASE/auto_update.sh"
head=$(git rev-parse HEAD)

now=$(date +%s)

# 入れる先: いまつながっている iPhone・iPad のうち、古い版のもの（端末ごとに記録する）
xcrun devicectl list devices --json-output "$CACHE/devices.json" > /dev/null 2>&1
connected=$(jq -r '.result.devices[]
  | select(.hardwareProperties.reality == "physical" and .hardwareProperties.platform == "iOS")
  | select(.connectionProperties.pairingState == "paired")
  | .hardwareProperties.udid' "$CACHE/devices.json" 2>/dev/null)
devices=""
for udid in $connected; do
  last_sha=""; last_time=0
  [ -f "$STATE/state-$udid" ] && read -r last_sha last_time < "$STATE/state-$udid"
  if [ "$FORCE" = 1 ] || [ "$head" != "$last_sha" ] || [ $((now - last_time)) -ge $MAX_AGE ]; then
    devices="$devices $udid"
  fi
done
if [ -z "$connected" ]; then echo "no iPhone or iPad is connected; will try again next time"; exit 0; fi
if [ -z "$devices" ]; then echo "up to date ($branch ${head:0:7}); nothing to do"; exit 0; fi

echo "building $branch ${head:0:7}"
rsync -a --delete --exclude '._*' --exclude '.DS_Store' --exclude '*.xcodeproj' "$REPO/app" "$REPO/ios" "$CACHE/src/"
cd "$CACHE/src/ios" || exit 1
sed -i '' "s/PRODUCT_BUNDLE_IDENTIFIER: com\.appplelppaz\.listening\.widgets/PRODUCT_BUNDLE_IDENTIFIER: $BUNDLE.widgets/; s/PRODUCT_BUNDLE_IDENTIFIER: com\.appplelppaz\.listening\$/PRODUCT_BUNDLE_IDENTIFIER: $BUNDLE/" project.yml
xcodegen generate --quiet || { echo "xcodegen failed"; exit 1; }
xcodebuild -project Listening.xcodeproj -scheme Listening -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$CACHE/build" -allowProvisioningUpdates DEVELOPMENT_TEAM=$TEAM build > "$CACHE/build.log" 2>&1 \
  || { grep -E "error:" "$CACHE/build.log" | head -10; echo "build failed (log: $CACHE/build.log)"; exit 1; }
APP="$CACHE/build/Build/Products/Release-iphoneos/Listening.app"

for udid in $devices; do
  name=$(jq -r --arg u "$udid" '.result.devices[] | select(.hardwareProperties.udid == $u) | .hardwareProperties.marketingName' "$CACHE/devices.json")
  for try in 1 2; do
    if xcrun devicectl device install app --device "$udid" "$APP" > "$CACHE/install.log" 2>&1; then
      echo "installed on $name"; echo "$head $now" > "$STATE/state-$udid"; break
    fi
    [ $try = 2 ] && echo "could not install on $name: $(grep -m1 -iE 'error|reset|locked' "$CACHE/install.log")"
    sleep 5
  done
done
