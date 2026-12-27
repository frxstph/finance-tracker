#!/bin/bash
# Temporary, test branch only.
set -x
P=ph.patrick.finance_tracker; O=tool/emu/out; rm -rf $O; mkdir -p $O
shot() { sleep "${2:-3}"; adb exec-out screencap -p > $O/$1.png; }
tapd() { adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb shell cat /sdcard/u.xml > $O/u.xml
  XY=$(python3 tool/emu/find.py $O/u.xml "$1"); echo "tap [$1] at $XY"; [ -n "$XY" ] && adb shell input tap $XY; }
adb shell wm size 1080x2400; adb shell wm density 480
adb shell cmd overlay enable com.android.internal.systemui.navbar.threebutton
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell appwidget grantbind --package $P --user 0
adb shell pm grant $P android.permission.POST_NOTIFICATIONS
page() { adb shell am start -W -S -n $P/.WidgetShots --es page $1; shot $1 4; }
for p in sizes states slim small big; do page $p; done
adb shell settings put system font_scale 1.3; for p in sizes slim small big; do mv $O/$p.png $O/keep_$p.png; page $p; mv $O/$p.png $O/${p}_bigtext.png; mv $O/keep_$p.png $O/$p.png; done
adb shell settings put system font_scale 1.0
# The real thing: a fresh app, the budget opened from the widget.
adb shell pm clear $P; adb shell pm grant $P android.permission.POST_NOTIFICATIONS
page live; mv $O/live.png $O/live_0_new.png
adb shell am start -W -n $P/.MainActivity; shot app_1_first 12
for i in 1 2 3 4; do adb shell input keyevent BACK; sleep 2; done
shot app_2_after_back 2
adb shell am start -W -n $P/.MainActivity; shot app_3_home 8
page live; mv $O/live.png $O/live_1_opened.png
tapd "Set a budget"; shot app_4_budget_from_widget 9
adb shell input text 12000; shot app_5_typed 3
tapd "Save"; shot app_6_saved 4
page live; mv $O/live.png $O/live_2_budget_set.png
tapd "Add a spend"; shot app_7_add_from_widget 7
adb logcat -d | grep -E "WidgetShots|AndroidRuntime|AppWidget|RemoteViews|BudgetWidget" | tail -80 > $O/log.txt
rm -f $O/u.xml; true
