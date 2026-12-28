#!/bin/bash
# Claude Code 暫存：還開著的 session 不論多久都保留；已結束的 scratchpad 閒置超過 CLAUDE_TMP_DAYS 天才刪；
# 有程式在用的保留；查不出對照時 s/ 整項不刪。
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
session 1 "$LIVE" aaaa-1 cli 111
session 2 999999 bbbb-2 cli 222          # 行程已經不在，登記檔沒清掉
session 3 "$LIVE" cccc-3 sdk-cli         # claude -p：沒有 scratchpad
# 對話內容提到別人的 scratchpad 不算那個 session 的
printf '%s\n' '{"text":"{\"scratchpadDirectory\":\"/private/tmp/claude-501/s/333/scratchpad\"}"}' >> "$H/.claude/projects/p/aaaa-1.jsonl"
pad 111 30d; pad 222 25H; pad 333 25H; pad 444 23H; pad 555 25H; pad 666 25H
touch "$CT/s/555/scratchpad/deep/f"      # 只有深層檔案是新的
(cd "$CT/s/666/scratchpad/deep" && exec sleep 600) & BG_PIDS="$BG_PIDS $!"
mkdir -p "$CT/proj/aaaa-1" "$CT/proj/bbbb-2"; ago 30d "$CT/proj/aaaa-1" "$CT/proj/bbbb-2"

echo "[dry-run 不刪]"
OUTFILE="$SB/dry.txt"
run_script "$H" > "$OUTFILE" 2>&1
a_eq "$?" 0 "dry-run exit 0"
a_exists "$CT/s/222" "dry-run：已結束的保留"
a_log "$OUTFILE" "[DRY-RUN] 會清除 Claude Code scratchpad/222" "dry-run log：列出已結束的"
a_log "$OUTFILE" "Claude Code scratchpad：保留 4 份（session 還開著 1、1 天內動過 2、有程式在用 1）" "dry-run log：保留的份數與原因"

echo "[查不出對照時整項不刪]"
session 4 "$LIVE" dddd-4 cli
OUTFILE="$SB/unknown.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222" "有開著的 session 對不到 scratchpad：已結束的也保留"
a_log "$OUTFILE" "session dddd-4（pid ${LIVE}）還開著，但查不到它的 scratchpad" "log：說明是哪個 session"
a_exists "$CT/proj/aaaa-1" "專案目錄：還開著的 session 30 天沒動也保留"
a_gone "$CT/proj/bbbb-2" "專案目錄：已結束超過 7 天的刪除"
printf 'broken' > "$H/.claude/sessions/4.json"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222" "登記檔讀不懂：保留"
rm "$H/.claude/sessions/4.json"
mv "$H/.claude/sessions" "$H/.claude/sessions.off"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$CT/s/222" "沒有 sessions 目錄：保留"
mv "$H/.claude/sessions.off" "$H/.claude/sessions"

echo "[apply]"
OUTFILE="$SB/apply.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_eq "$?" 0 "apply exit 0"
a_exists "$CT/s/111/scratchpad/deep/f" "還開著的 session：30 天沒動也保留"
a_gone "$CT/s/222" "行程已不在的 session：25 小時沒動刪除"
a_gone "$CT/s/333" "別的對話只是提到它：照刪"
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
for v in 0 abc; do
    env -i HOME="$H" PATH="$SB/fakebin:/usr/bin:/bin" CODE_SIGN_CLONE_BASE="$SB/X" CLAUDE_TMP_DIR="$CT" LOG_DIR="$SB/logs" \
        DISABLE_TOOL_COMMANDS=true CLAUDE_TMP_DAYS="$v" /bin/bash "$SCRIPT" > "$SB/days.txt" 2>&1
    a_eq "$?" 2 "CLAUDE_TMP_DAYS='${v}' → exit 2"
done
finish
