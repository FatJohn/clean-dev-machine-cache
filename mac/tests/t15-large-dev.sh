#!/bin/bash
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/h"
mkdir -p "$H/.gradle/caches/9.9" "$H/Library/Android/sdk/ndk/28" "$SB/claude tmp/s/777"
# 以假 du 驗證排名和門檻，避免建立大型測試檔案。
cat > "$SB/fakebin/du" <<'DU'
#!/bin/bash
case "$2" in
    */777) echo 204800 ;;
    */9.9) echo 102400 ;;
    *) echo 102399 ;;
esac
DU
chmod +x "$SB/fakebin/du"
run_script "$H" --large-dev > "$SB/log"
a_eq "$(grep -E ' — .+ — /' "$SB/log" | sed 's|.*/||' | paste -sd, -)" "777,9.9" "容量排序與 100 MiB 門檻"
run_script "$H" --large-dev --apply > "$SB/log" 2>&1
a_eq "$?" 2 "大型目錄報告拒絕刪除"
finish
