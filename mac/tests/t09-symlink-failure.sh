#!/bin/bash
# symlink 一律略過（clean 與 clean_older 都是）；清除失敗時記 ERROR、exit 1，已清的保留。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/h"; mkdir -p "$H"

echo "[symlink 的 DerivedData／iOS DeviceSupport]"
mkdir -p "$SB/outside/dd/p1" "$SB/outside/ds/old" "$H/Library/Developer/Xcode"; old "$SB/outside/ds/old"
ln -s "$SB/outside/dd" "$H/Library/Developer/Xcode/DerivedData"
ln -s "$SB/outside/ds" "$H/Library/Developer/Xcode/iOS DeviceSupport"
OUTFILE="$SB/r.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "exit 0"
a_exists "$SB/outside/dd/p1" "symlink 指到的 DerivedData 內容保留"
a_exists "$SB/outside/ds/old" "symlink 指到的 DeviceSupport 舊項目保留"
if any_real_busy xcode xcodebuild; then
    skip "真實機器上 Xcode／xcodebuild 在跑，DerivedData 在 symlink 檢查前就被跳過"
else
    a_log "$OUTFILE" "是 symlink，為安全起見略過：Xcode DerivedData" "log：DerivedData symlink 略過"
fi
if real_busy xcode; then
    skip "真實機器上 Xcode 在跑，DeviceSupport 在 symlink 檢查前就被跳過"
else
    a_log "$OUTFILE" "是 symlink，為安全起見略過：iOS DeviceSupport" "log：DeviceSupport symlink 略過（clean_older）"
fi

echo "[清除失敗：uchg 鎖住的檔案]"
CT="$SB/claude tmp/proj"
mkdir -p "$CT/oldsess/sub" "$CT/gone" "$CT"/z{1,2,3,4,5,6,7,8}; echo x > "$CT/oldsess/sub/locked"
old "$CT/oldsess/sub/locked"
# 列舉順序不固定，鎖住的與可刪的都多放幾份，讓失敗那份之後一定還有別的
for n in 1 2 3; do cp -Rp "$CT/oldsess" "$CT/lock$n"; chflags uchg "$CT/lock$n/sub/locked"; old "$CT/lock$n/sub" "$CT/lock$n"; done
chflags uchg "$CT/oldsess/sub/locked"; old "$CT/oldsess/sub" "$CT/oldsess" "$CT/gone" "$CT"/z?
OUTFILE="$SB/f1.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_eq "$?" 1 "exit 1"
a_exists "$CT/oldsess/sub/locked" "鎖住的檔案還在"
a_gone "$CT/gone" "同一輪其他舊 session 照樣刪除"
a_eq "$(find "$CT" -mindepth 1 -maxdepth 1 -name 'z?' | wc -l | tr -d ' ')" 0 "失敗那份之後的也照樣刪除"
a_log "$OUTFILE" "✗ 清除失敗（權限或檔案被佔用）：Claude Code 暫存 proj" "log：ERROR 清除失敗"
chflags -R nouchg "$CT"; rm -rf "${CT:?}"/oldsess "${CT:?}"/lock?

echo "[清除失敗：clean_older 回報剩餘項目數]"
DS="$H/Library/Developer/Xcode/macOS DeviceSupport"
mkdir -p "$DS/locked" "$DS/gone"; echo x > "$DS/locked/f"; chflags uchg "$DS/locked/f"; old "$DS/locked" "$DS/gone"
OUTFILE="$SB/f3.txt"
printf '#!/bin/bash\nexit 1\n' > "$SB/fakebin/pgrep"; chmod +x "$SB/fakebin/pgrep"   # 真實機器開著 Xcode 也照測
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
rc=$?
rm "$SB/fakebin/pgrep"
a_eq "$rc" 1 "exit 1"
a_exists "$DS/locked/f" "鎖住的檔案還在"
a_gone "$DS/gone" "同一輪其他舊項目照樣刪除"
a_log "$OUTFILE" "仍有 1 個超過 90 天的項目" "log：回報剩餘項目數"
chflags -R nouchg "$DS/locked"; rm -rf "${DS:?}"

echo "[清除失敗：chmod 000 的子目錄]"
mkdir -p "$CT/old2/sub"; echo y > "$CT/old2/sub/f"; old "$CT/old2/sub/f" "$CT/old2/sub"; chmod 000 "$CT/old2/sub"; old "$CT/old2"
OUTFILE="$SB/f2.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_eq "$?" 1 "exit 1"
a_exists "$CT/old2" "讀不到的子目錄所在 session 還在"
a_log "$OUTFILE" "✗ 清除失敗（權限或檔案被佔用）：Claude Code 暫存 proj" "log：ERROR 清除失敗"
chmod 755 "$CT/old2/sub"

finish
