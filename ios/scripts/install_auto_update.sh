#!/bin/bash
# auto_update.sh を Mac の launchd に登録する（6時間ごとと、Mac にログインしたとき。新しい版がなく、3日以内に入れていれば何もしない）。
# 止めるとき:  launchctl bootout gui/$(id -u)/com.appplelppaz.listening.autoupdate
set -eu
LABEL=com.appplelppaz.listening.autoupdate
SCRIPT=/Volumes/Data/Claude/App_Development/podcastdrive/repo/ios/scripts/auto_update.sh
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$SCRIPT</string></array>
  <key>StartInterval</key><integer>21600</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Caches/ListeningAuto.launchd.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Caches/ListeningAuto.launchd.log</string>
</dict>
</plist>
EOF
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Registered $LABEL"
