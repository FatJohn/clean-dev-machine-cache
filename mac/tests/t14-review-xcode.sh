#!/bin/bash
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/h"
D="$H/Library/Developer/Xcode/iOS DeviceSupport"
T="$H/C/com.apple.dt.Instruments/path_manager"
A='iPhone13,3 27.2 (24B119)'
B='xrtmp__45759.Wf2at5ALLX'
mkdir -p "$D/$A" "$T/$B" "$T/saved.trace" "$H/Library/Developer/Xcode/DerivedData/keep"
echo sample > "$T/$B/data"
# shellcheck disable=SC2016
printf '%s\n' '#!/bin/bash' 'echo "$HOME/C/"' > "$SB/fakebin/getconf"
printf '%s\n' '#!/bin/bash' 'exit 1' > "$SB/fakebin/pgrep"
chmod +x "$SB/fakebin/getconf" "$SB/fakebin/pgrep" || exit 2
run_script "$H" --review-xcode > "$SB/log" <<< "$A"
a_log "$SB/log" "$A" "列出實機版本"
a_log "$SB/log" "$B" "列出暫存錄製"
a_exists "$D/$A" "預覽不刪"
run_script "$H" --review-xcode --apply > "$SB/log" <<ANSWERS
$A

ANSWERS
a_gone "$D/$A" "明確同意才清真機資料"
a_exists "$T/$B" "Enter 保留"
run_script "$H" --review-xcode --apply > "$SB/log" <<< "$B"
a_gone "$T/$B" "清暫存錄製"
a_exists "$T/saved.trace" "保留已存錄製"
a_exists "$H/Library/Developer/Xcode/DerivedData/keep" "不跑 A 級"
run_script "$H" --review-xcode --include-caches > "$SB/log" 2>&1
a_eq "$?" 2 "拒絕混用"
mkdir -p "$T/$B" "$H/out"
echo sample > "$T/$B/data"
ln -s "$H/out" "$D/$A"
run_script "$H" --review-xcode --apply > "$SB/log" <<< "$A"
a_exists "$D/$A" "保留連結"
printf '%s\n' '#!/bin/bash' 'exit 0' > "$SB/fakebin/pgrep"
run_script "$H" --review-xcode --apply > "$SB/log" <<< "$B"
a_exists "$T/$B" "使用中保留"
printf '%s\n' '#!/bin/bash' 'exit 2' > "$SB/fakebin/pgrep"
run_script "$H" --review-xcode --apply > "$SB/log" <<< "$B"
a_eq "$?" 1 "pgrep 失敗回報錯誤"
a_exists "$T/$B" "無法確認擁有者時保留"
finish
