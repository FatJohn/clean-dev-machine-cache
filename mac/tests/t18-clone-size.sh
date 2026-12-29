#!/bin/bash
# code_sign_clone 的大小不可信（APFS clone，du 每份都算一次）：不印大小、不計入總量，但照樣會清。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/home"; mkdir -p "$H/Library/Logs/JetBrains"
dd if=/dev/zero of="$H/Library/Logs/JetBrains/idea.log" bs=1024 count=3072 2>/dev/null
CHROME="$SB/X/com.google.Chrome.code_sign_clone"
EDGE="$SB/X/com.microsoft.edgemac.code_sign_clone"
SHARED="與 app 本體共用空間，實際釋放通常很少，不計入總量"

# fake_running <process 名稱>  pgrep 只認得這一個在跑，不受真實機器影響；空字串＝都沒在跑
fake_running() {
    # shellcheck disable=SC2016  # $2 是寫進假 pgrep 的內容，要在那裡展開
    printf '#!/bin/bash\n[ -n "%s" ] && [ "$2" = "%s" ]\n' "$1" "$1" > "$SB/fakebin/pgrep"
    chmod +x "$SB/fakebin/pgrep"
}
mkclones() {
    mkdir -p "$CHROME/c1" "$EDGE/e1"
    dd if=/dev/zero of="$CHROME/c1/app" bs=1024 count=20480 2>/dev/null
    dd if=/dev/zero of="$EDGE/e1/app" bs=1024 count=20480 2>/dev/null
}
total() { sed -n "s/.*${2}（.*未計入）：//p" "$1"; }

fake_running ""
run_script "$H" > "$SB/none.txt" 2>&1
mkclones
run_script "$H" > "$SB/dry.txt" 2>&1
a_log "$SB/dry.txt" "會清除 Chrome code_sign_clone（更新留下的簽章副本） — ${SHARED} — ${CHROME}" "dry-run：Chrome 標明共用空間"
a_log "$SB/dry.txt" "會清除 Edge code_sign_clone（更新留下的簽章副本） — ${SHARED} — ${EDGE}" "dry-run：Edge 標明共用空間"
a_eq "$(total "$SB/none.txt" 可釋放)" "3.0 MB" "對照：沒有副本時總量是 3 MB 的 log"
a_eq "$(total "$SB/dry.txt" 可釋放)" "3.0 MB" "dry-run：副本不計入總量"

for b in "Chrome|Google Chrome" "Edge|Microsoft Edge"; do
    fake_running "${b#*|}"
    run_script "$H" > "$SB/busy.txt" 2>&1
    a_logend "$SB/busy.txt" "會跳過 ${b%%|*} code_sign_clone：${b#*|} 正在執行" "${b%%|*} 在跑：跳過，且不印大小"
done

fake_running ""
run_script "$H" --apply > "$SB/apply.txt" 2>&1
a_eq "$?" 0 "apply：exit 0"
a_empty_dir "$CHROME" "apply：Chrome 副本仍會清"
a_empty_dir "$EDGE" "apply：Edge 副本仍會清"
a_log "$SB/apply.txt" "已清除 Chrome code_sign_clone（更新留下的簽章副本） — ${SHARED} — ${CHROME}" "apply：Chrome 標明共用空間"
a_log "$SB/apply.txt" "已清除 JetBrains IDE logs — 釋放 3.0 MB" "apply：其他項目照樣印釋放大小"
a_eq "$(total "$SB/apply.txt" 已釋放)" "3.0 MB" "apply：副本不計入總量"

finish
