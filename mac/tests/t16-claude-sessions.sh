#!/bin/bash
# Claude Code 暫存：還開著的 session 不論多久都保留；已結束的 scratchpad 閒置超過 CLAUDE_TMP_DAYS 天才刪；
# 有程式在用的、查不到所屬 session 的保留；查不出對照時 s/ 整項不刪；刪除途中重新開啟的 session 不刪。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/h"; CT="$SB/claude tmp"
mkdir -p "$H/.claude/sessions" "$H/.claude/projects/p" "$CT/s"
sleep 600 & LIVE=$!; BG_PIDS="$LIVE"

pad() { mkdir -p "$CT/s/$1/scratchpad/deep"; touch "$CT/s/$1/scratchpad/deep/f"; ago "$2" "$CT/s/$1/scratchpad/deep/f" "$CT/s/$1/scratchpad/deep" "$CT/s/$1/scratchpad" "$CT/s/$1"; }
# session <檔名> <pid> <session id> <entrypoint> [scratchpad 編號]
session() {
    printf '{\n  "pid": %s,\n  "sessionId": "%s",\n  "pidDomain": "darwin",\n  "entrypoint": "%s",\n  "bridgeSessionId": "session_x"\n}\n' "$2" "$3" "$4" > "$H/.claude/sessions/$1.json"
    printf '{"type":"mode"}\n' > "$H/.claude/projects/p/$3.jsonl"
    [ -z "${5:-}" ] || printf '{"snapshot":{"scratchpadDirectory":"/private/tmp/claude-501/s/%s/scratchpad"}}\n' "$5" >> "$H/.claude/projects/p/$3.jsonl"
}
# own <編號...>  已結束的 session 的對話紀錄（沒有登記檔）
own() { local n; for n in "$@"; do printf '{"snapshot":{"scratchpadDirectory":"/private/tmp/claude-501/s/%s/scratchpad"}}\n' "$n" > "$H/.claude/projects/p/ended-$n.jsonl"; done; }
session 1 "$LIVE" aaaa-1 cli 111
session 2 999999 bbbb-2 cli 222          # 行程已經不在，登記檔沒清掉
session 3 "$LIVE" cccc-3 sdk-cli         # claude -p：沒有 scratchpad
# 對話內容提到別人的 scratchpad 不算那個 session 的
printf '%s\n' '{"text":"{\"scratchpadDirectory\":\"/private/tmp/claude-501/s/333/scratchpad\"}"}' >> "$H/.claude/projects/p/aaaa-1.jsonl"
pad 111 30d; pad 222 25H; pad 333 25H; pad 444 23H; pad 555 25H; pad 666 25H; pad 999 30d
own 333 444 555 666 777 888             # 999 沒有任何對話紀錄提到
touch "$CT/s/555/scratchpad/deep/f"      # 只有深層檔案是新的
(cd "$CT/s/666/scratchpad/deep" && exec sleep 600) & BG_PIDS="$BG_PIDS $!"
mkdir -p "$CT/proj/aaaa-1" "$CT/proj/bbbb-2"; ago 30d "$CT/proj/aaaa-1" "$CT/proj/bbbb-2"

echo "[dry-run 不刪]"
OUTFILE="$SB/dry.txt"
run_script "$H" > "$OUTFILE" 2>&1
a_eq "$?" 0 "dry-run exit 0"
a_exists "$CT/s/222" "dry-run：已結束的保留"
a_log "$OUTFILE" "[DRY-RUN] 會清除 Claude Code scratchpad/222" "dry-run log：列出已結束的"
a_logend "$OUTFILE" "claude tmp/s/222" "dry-run 不改名（路徑是原名）"
a_log "$OUTFILE" "Claude Code scratchpad：保留 5 份（session 還開著 1、1 天內動過 2、有程式在用 1、查不到所屬 session 1）" "dry-run log：保留的份數與原因"

echo "[登記檔讀不到或讀不懂：連專案目錄也不刪]"
OUTFILE="$SB/blind.txt"
printf 'broken' > "$H/.claude/sessions/4.json"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222" "登記檔讀不懂：scratchpad 保留"
a_exists "$CT/proj/bbbb-2" "登記檔讀不懂：專案目錄保留"
rm "$H/.claude/sessions/4.json"
chmod 000 "$H/.claude/sessions"
run_script "$H" --apply > "$OUTFILE" 2>&1
chmod 700 "$H/.claude/sessions"
a_exists "$CT/s/111" "sessions 目錄讀不到：開著的 scratchpad 保留"
a_exists "$CT/s/222" "sessions 目錄讀不到：scratchpad 保留"
a_exists "$CT/proj/bbbb-2" "sessions 目錄讀不到：專案目錄保留"
a_log "$OUTFILE" "讀不到 $H/.claude/sessions" "log：說明原因"

echo "[lsof 沒有輸出時整項不刪]"
sed 's|/usr/sbin/lsof|/usr/bin/false|' "$SCRIPT" > "$SB/nolsof.sh"
a_count "$SB/nolsof.sh" "/usr/bin/false -nP" 1 "前提：lsof 已換成沒有輸出的指令"
REAL_SCRIPT="$SCRIPT"; SCRIPT="$SB/nolsof.sh"
run_script "$H" --apply > "$OUTFILE" 2>&1
SCRIPT="$REAL_SCRIPT"
a_exists "$CT/s/222" "lsof 沒有輸出：保留"
a_log "$OUTFILE" "lsof 沒有輸出" "log：說明原因"

echo "[查不出對照時整項不刪]"
session 4 "$LIVE" dddd-4 cli
OUTFILE="$SB/unknown.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222" "有開著的 session 對不到 scratchpad：已結束的也保留"
a_log "$OUTFILE" "session dddd-4（pid ${LIVE}）還開著，但查不到它的 scratchpad" "log：說明是哪個 session"
a_exists "$CT/proj/aaaa-1" "專案目錄：還開著的 session 30 天沒動也保留"
a_gone "$CT/proj/bbbb-2" "專案目錄：已結束超過 7 天的刪除"
sed 's/"pidDomain": "darwin"/"name": "sdk-cli"/' "$H/.claude/sessions/4.json" > "$SB/4.json"; mv "$SB/4.json" "$H/.claude/sessions/4.json"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222" "互動 session 只是名稱叫 sdk-cli：不當成 claude -p"
rm "$H/.claude/sessions/4.json"
mv "$H/.claude/sessions" "$H/.claude/sessions.off"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222" "沒有 sessions 目錄：保留"
mv "$H/.claude/sessions.off" "$H/.claude/sessions"

# 假 mv：第一次改名某一份 scratchpad 的當下執行 $SB/on-mv，模擬「檢查之後、刪除之前」狀態改變
# shellcheck disable=SC2016  # $1 與 $@ 是寫進假 mv 的內容
printf '#!/bin/bash\ncase "$1" in */s/%s) [ ! -f "%s" ] || { . "%s"; rm "%s"; } ;; esac\nexec /bin/mv "$@"\n' 222 "$SB/on-mv" "$SB/on-mv" "$SB/on-mv" > "$SB/fakebin/mv"
chmod +x "$SB/fakebin/mv"
echo "[刪除途中 session 重新開啟]"
printf 'printf "{\\"pid\\": %s, \\"sessionId\\": \\"bbbb-2\\", \\"entrypoint\\": \\"cli\\"}" > "%s"\n' "$LIVE" "$H/.claude/sessions/5.json" > "$SB/on-mv"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_gone "$SB/on-mv" "前提：狀態改變有發生"
a_exists "$CT/s/222/scratchpad/deep/f" "檢查之後才 resume 的 session：改回原名保留"
a_gone "$CT/s/.cleaning-222" "沒有留下改名後的目錄"
a_gone "$CT/s/333" "同一輪其他已結束的照刪（別的對話只是提到它也不算開著）"
rm "$H/.claude/sessions/5.json"
echo "[量大小時 session 重新開啟]"
pad 334 25H; own 334
# shellcheck disable=SC2016  # $* 與 $@ 是寫進假 du 的內容
printf '#!/bin/bash\necho "$*" >> "'"$SB/du.log"'"\ncase "$*" in */s/.cleaning-222) printf "{\\"pid\\": %s, \\"sessionId\\": \\"bbbb-2\\", \\"entrypoint\\": \\"cli\\"}" > "%s" ;; esac\nexec /usr/bin/du "$@"\n' "$LIVE" "$H/.claude/sessions/5.json" > "$SB/fakebin/du"
chmod +x "$SB/fakebin/du"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$H/.claude/sessions/5.json" "前提：狀態改變有發生"
a_exists "$CT/s/222/scratchpad/deep/f" "量大小時才 resume 的 session：改回原名保留"
a_gone "$CT/s/334" "同一輪已結束的照刪"
a_count "$SB/du.log" "/s/.cleaning-334" 1 "大小只在重查之前量一次，重查後直接刪"
rm "$H/.claude/sessions/5.json" "$SB/fakebin/du"
echo "[掃整棵樹時 session 重新開啟]"
# shellcheck disable=SC2016  # $* 與 $@ 是寫進假 find 的內容
printf '#!/bin/bash\n/usr/bin/find "$@"; rc=$?\ncase "$*" in */s/.cleaning-222*-mmin*) printf "{\\"pid\\": %s, \\"sessionId\\": \\"bbbb-2\\", \\"entrypoint\\": \\"cli\\"}" > "%s" ;; esac\nexit $rc\n' "$LIVE" "$H/.claude/sessions/5.json" > "$SB/fakebin/find"
chmod +x "$SB/fakebin/find"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$H/.claude/sessions/5.json" "前提：狀態改變有發生"
a_exists "$CT/s/222/scratchpad/deep/f" "最後一次掃檔案時才 resume 的 session：改回原名保留"
rm "$H/.claude/sessions/5.json" "$SB/fakebin/find"
echo "[改回原名時原名已被重新建立]"
# shellcheck disable=SC2016  # $1 與 $@ 由假 mv 執行時展開
printf 'printf "{\\"pid\\": %s, \\"sessionId\\": \\"bbbb-2\\", \\"entrypoint\\": \\"cli\\"}" > "%s"; /bin/mv "$@"; mkdir -p "$1"; touch "$1/new"; exit 0\n' "$LIVE" "$H/.claude/sessions/5.json" > "$SB/on-mv"
run_script "$H" --apply > "$OUTFILE" 2>&1
rm "$H/.claude/sessions/5.json" "$SB/on-mv"
a_exists "$CT/s/.cleaning-222/scratchpad/deep/f" "舊內容留在改名後的位置"
a_exists "$CT/s/222/new" "新建立的內容沒被蓋掉"
a_gone "$CT/s/222/.cleaning-222" "沒有搬進新目錄裡"
a_log "$OUTFILE" "無法改回原名" "log：提醒內容在哪裡"
rm -rf "${CT:?}/s/222"; /bin/mv "$CT/s/.cleaning-222" "$CT/s/222"
echo "[改名失敗]"
printf '#!/bin/bash\nexit 1\n' > "$SB/fakebin/mv.fail"; chmod +x "$SB/fakebin/mv.fail"
/bin/mv "$SB/fakebin/mv" "$SB/mv.keep"; /bin/mv "$SB/fakebin/mv.fail" "$SB/fakebin/mv"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_eq "$?" 1 "改名失敗：exit 1"
a_exists "$CT/s/222/scratchpad/deep/f" "改名失敗：不刪"
/bin/mv "$SB/mv.keep" "$SB/fakebin/mv"
echo "[刪除途中登記檔變成讀不懂]"
printf 'printf broken > "%s"\n' "$H/.claude/sessions/5.json" > "$SB/on-mv"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_gone "$SB/on-mv" "前提：狀態改變有發生"
a_exists "$CT/s/222/scratchpad/deep/f" "途中無法確認：改回原名保留"
a_log "$OUTFILE" "其餘不刪" "log：說明停在這裡"
rm "$H/.claude/sessions/5.json" "$SB/fakebin/mv"

echo "[apply]"
mv "$CT/s/111" "$CT/s/.cleaning-111"; mkdir -p "$CT/s/.cleaning-333" "$CT/s/.cleaning-222"; ago 30d "$CT/s/.cleaning-333" "$CT/s/.cleaning-222"
touch "$CT/s/.cleaning-222/f"            # 上次留下的那份還不能刪，原名那份不能搬進去
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222/scratchpad/deep/f" "同名的上次留下一份：這輪先不動"
a_log "$OUTFILE" "內容可能不完整：Claude Code scratchpad/111" "log：提醒上次刪到一半"
a_gone "$CT/s/.cleaning-222/222" "沒有搬進上次留下的那份裡"
rm -rf "${CT:?}/s/.cleaning-222"
OUTFILE="$SB/apply.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_eq "$?" 0 "apply exit 0"
a_exists "$CT/s/111/scratchpad/deep/f" "還開著的 session：30 天沒動也保留"
a_gone "$CT/s/222" "行程已不在的 session：25 小時沒動刪除"
a_exists "$CT/s/999" "查不到所屬 session：30 天沒動也保留"
a_gone "$CT/s/.cleaning-333" "上次中斷留下的：已結束的刪除"
a_gone "$CT/s/.cleaning-111" "上次中斷留下的：session 又開著就改回原名"
a_exists "$CT/s/444" "23 小時前動過：保留"
a_exists "$CT/s/555" "深層檔案剛改過：保留"
a_exists "$CT/s/666" "有程式的 cwd 在裡面：保留"
a_exists "$CT/s" "s 目錄本身保留"

echo "[CLAUDE_TMP_DAYS]"
pad 777 47H; pad 888 49H
env -i HOME="$H" PATH="$SB/fakebin:/usr/bin:/bin" CODE_SIGN_CLONE_BASE="$SB/X" CLAUDE_TMP_DIR="$CT" LOG_DIR="$SB/logs" \
    DISABLE_TOOL_COMMANDS=true CLAUDE_TMP_DAYS=2 /bin/bash "$SCRIPT" --apply > "$SB/days.txt" 2>&1
a_exists "$CT/s/777" "CLAUDE_TMP_DAYS=2：47 小時保留"
a_gone "$CT/s/888" "CLAUDE_TMP_DAYS=2：49 小時刪除"
for v in 0 abc 100000 99999999999999999; do
    env -i HOME="$H" PATH="$SB/fakebin:/usr/bin:/bin" CODE_SIGN_CLONE_BASE="$SB/X" CLAUDE_TMP_DIR="$CT" LOG_DIR="$SB/logs" \
        DISABLE_TOOL_COMMANDS=true CLAUDE_TMP_DAYS="$v" /bin/bash "$SCRIPT" > "$SB/days.txt" 2>&1
    a_eq "$?" 2 "CLAUDE_TMP_DAYS='${v}' → exit 2"
done

echo "[CLAUDE_TMP_DIR 是 HOME 或它的上層]"
HH="$SB/up/me"; mkdir -p "$HH/Documents/old" "$HH/.claude/sessions"; ago 30d "$HH/Documents/old" "$HH/Documents"
sb_guard "$HH"
for v in "$SB/up" "$HH"; do
    env -i HOME="$HH" PATH="$SB/fakebin:/usr/bin:/bin" CODE_SIGN_CLONE_BASE="$SB/X" CLAUDE_TMP_DIR="$v" LOG_DIR="$SB/logs" \
        DISABLE_TOOL_COMMANDS=true /bin/bash "$SCRIPT" --apply > "$SB/up.txt" 2>&1
    a_eq "$?" 1 "exit 1"
    a_exists "$HH/Documents/old" "家目錄的內容保留"
    a_log "$SB/up.txt" "拒絕清除危險路徑：Claude Code 暫存" "log：拒絕"
done
finish
