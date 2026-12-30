#!/bin/bash
# 類別選擇與 --keep-simulator：
#   - 指定哪一類就只清哪一類，可疊加；--preset 是固定組合；都沒指定等於 light
#   - 舊的 --include-* exit 2，不當成新旗標的同義（舊的會連 basic 一起清）
#   - --keep-simulator 保留指定的 iOS 模擬器與 AVD；任何一個名稱找不到就整類不清
# 呼叫 simctl 的案例用沙盒裡的假 xcrun；PATH 只有沙盒與 /bin，不會碰到 /usr/bin/xcrun。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
printf '#!/bin/bash\nexit 1\n' > "$SB/fakebin/pgrep"; chmod +x "$SB/fakebin/pgrep"
H="$SB/home dir"; P="$SB/projects"; AVD="$H/.android/avd"; I="$H/Library/Android/sdk/system-images"
G=google_apis/arm64-v8a
OUTFILE="$SB/out.txt"

seed() {
    rm -rf "${H:?}" "${P:?}"
    mkdir -p "$H/Library/Developer/Xcode/DerivedData/x" "$H/.dartServer/x" "$P/app/node_modules/x" "$AVD"
    touch "$P/app/package.json"; old "$P/app/node_modules"
    local n
    for n in Alpha Beta; do
        mkdir -p "$AVD/$n.avd"
        printf 'image.sysdir.1=system-images/android-34/%s/\n' "$G" > "$AVD/$n.avd/config.ini"
        printf 'path=%s\n' "$AVD/$n.avd" > "$AVD/$n.ini"
    done
    for n in 33 34 35; do mkdir -p "$I/android-$n/$G"; touch "$I/android-$n/$G/system.img"; done
}
# ran  印出這次真的清掉了哪幾類（各類放一個代表項目）
ran() {
    local r=""
    [ -e "$H/Library/Developer/Xcode/DerivedData/x" ] || r="$r basic"
    [ -e "$H/.dartServer" ] || r="$r caches"
    [ -e "$P/app/node_modules" ] || r="$r projects"
    [ -e "$AVD/Alpha.ini" ] || r="$r simulators"
    echo "${r# }"
}
# picks <預期清掉的類別> [參數...]
picks() {
    local want="$1"; shift
    seed
    run_script "$H" --apply "$@" > "$OUTFILE" 2>&1
    a_eq "$?" 0 "[${*:-沒有旗標}] exit 0"
    a_eq "$(ran)" "$want" "[${*:-沒有旗標}] 只清：${want}"
}
echo "[指定哪一類就只清哪一類]"
picks "basic"
picks "basic" --basic
picks "caches" --caches
picks "simulators" --simulators
picks "projects" --projects "$P"
picks "caches projects simulators" --caches --simulators --projects "$P"
CPD="$P" picks "projects" --projects
CPD="$P" picks "projects" --projects --stale-days 30
CPD="$P" picks "basic caches" --basic --caches
echo "[組合]"
CPD="$P" picks "basic" --preset light
CPD="$P" picks "basic caches" --preset standard
CPD="$P" picks "basic caches projects simulators" --preset full
picks "basic caches simulators" --preset full
a_log "$OUTFILE" "=== projects：沒有設定 CLEAN_PROJECT_DIRS，略過 ===" "full 沒設專案目錄：說明略過"
picks "basic projects" --preset light --projects "$P"
picks "basic simulators" --preset light --simulators

echo "[不接受的參數：exit 2，什麼都不清]"
# rejects <訊息片段> <參數...>
rejects() {
    local msg="$1"; shift
    seed
    run_script "$H" --apply "$@" > "$OUTFILE" 2>&1
    a_eq "$?" 2 "[$*] exit 2"
    a_log "$OUTFILE" "$msg" "[$*] 說明原因"
    a_eq "$(ran)" "" "[$*] 什麼都沒清"
}
rejects "--include-caches 已改成 --caches，而且只清這一類；要和以前一樣連 basic 一起清，用 --preset standard" --include-caches
rejects "--include-simulators 已改成 --simulators，而且只清這一類；要和以前一樣連 basic 一起清，用 --basic --simulators" --include-simulators
rejects "--include-projects 已改成 --projects（不帶目錄），而且只清這一類；要和以前一樣連 basic 一起清，用 --basic --projects" --include-projects
rejects "--preset 只能是" --preset all
rejects "--preset 只能是" --preset
rejects "--keep-simulator 需要一個模擬器名稱" --simulators --keep-simulator
rejects "--keep-simulator 需要一個模擬器名稱" --keep-simulator --simulators
rejects "--keep-simulator 只能搭配" --caches --keep-simulator Alpha
rejects "需要先設定環境變數 CLEAN_PROJECT_DIRS" --projects

echo "[舊版系統映像：只有 --simulators 會清，預覽與實際一致]"
seed; run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_exists "$I/android-33/$G" "standard：不碰系統映像"
seed; run_script "$H" --simulators > "$OUTFILE" 2>&1
a_log "$OUTFILE" "會清除 Android system-image 舊版本 android-33/$G" "預覽：列出沒人用的舊映像"
a_log "$OUTFILE" "有 AVD 在用，保留 android-34/$G" "預覽：有 AVD 在用的保留"
a_log "$OUTFILE" "Android AVD：目前有 Alpha" "預覽：列出 AVD 名稱"
run_script "$H" --apply --simulators > "$OUTFILE" 2>&1
a_gone "$I/android-33/$G" "apply：沒人用的舊映像刪除"
a_exists "$I/android-34/$G" "apply：預覽說保留的映像這次就不刪（用它的 AVD 同一次被刪也一樣）"
a_empty_dir "$AVD" "apply：AVD 全部清空"

echo "[--keep-simulator：Android AVD]"
seed
mkdir -p "$AVD/gradle-managed" "$AVD/Data.avd" "$AVD/Lost.avd"
cp "$AVD/Beta.avd/config.ini" "$AVD/Data.avd/config.ini"; cp "$AVD/Beta.avd/config.ini" "$AVD/Lost.avd/config.ini"
rm -r "$AVD/Beta.avd"; printf 'path=%s\r\n' "$AVD/Data.avd" > "$AVD/Beta.ini"      # 資料目錄與名稱不同
run_script "$H" --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
a_exists "$AVD/Alpha.avd" "dry-run：不刪"
a_log "$OUTFILE" "[DRY-RUN] 會清除 Android AVD Alpha（" "dry-run：列出沒保留的"
run_script "$H" --apply --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
a_eq "$?" 0 "exit 0"
a_gone "$AVD/Alpha.avd" "沒保留的資料刪除"
a_gone "$AVD/Alpha.ini" "沒保留的 .ini 刪除"
a_exists "$AVD/Lost.avd" "沒有 .ini 的資料目錄：不確定是誰的，保留"
a_exists "$AVD/Beta.ini" "要保留的 .ini 保留"
a_exists "$AVD/Data.avd/config.ini" "要保留的 AVD 的資料目錄（名稱不同）保留"
a_exists "$AVD/gradle-managed" "不是單獨一台的目錄不動"
a_exists "$I/android-34/$G" "要保留的 AVD 用的映像保留"

# beta_ini <.ini 內容> [資料目錄]  Beta 的資料改放在 Data.avd（或指定的目錄），.ini 換成指定內容，然後保留 Beta 執行 apply
beta_ini() {
    seed
    local data="${2:-$AVD/Data.avd}"
    mkdir -p "$(dirname "$data")"; mv "$AVD/Beta.avd" "$data"
    printf '%b' "$1" > "$AVD/Beta.ini"
    run_script "$H" --apply --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
    a_exists "$data/config.ini" "保留的資料還在：$3"
}
beta_ini "path=/nonexistent/.android/avd/Data.avd\npath.rel=avd/Data.avd\n" "" "path= 失效（家目錄改名），path.rel= 有效"
a_gone "$AVD/Alpha.avd" "path.rel= 認得出來：其他 AVD 照刪"
beta_ini "path=$AVD/Data.avd  \r\n" "" "path= 結尾有空白與 CRLF"
a_gone "$AVD/Alpha.avd" "結尾空白認得出來：其他 AVD 照刪"
beta_ini "path=$AVD/Alpha.avd/inner\n" "$AVD/Alpha.avd/inner" "資料放在另一台的目錄裡"
if [ "$SB/X" -ef "$SB/x" ] || { mkdir -p "$SB/Case" && [ "$SB/Case" -ef "$SB/case" ]; }; then
    beta_ini "path=$AVD/data.AVD\n" "" "path= 只有大小寫不同（檔案系統不分大小寫）"
    a_gone "$AVD/Alpha.avd" "大小寫不同認得出來：其他 AVD 照刪"
else
    skip "檔案系統分大小寫，略過 path= 大小寫不同的案例"
fi
# .ini 損壞或指錯，但指到的是另一台存在的 AVD：看起來找到了，真正的資料也不能刪
for c in " path=$AVD/Data.avd\npath.rel=avd/Alpha.avd\n" "\0357\0273\0277path=$AVD/Data.avd\npath.rel=avd/Alpha.avd\n" "path=\npath=$AVD/Data.avd\npath.rel=avd/Alpha.avd\n" "path=$AVD/Alpha.avd\n"; do
    beta_ini "$c" "" "指到另一台（${c}）"
done
mkdir -p "$SB/empty"
for c in "" "path=/nonexistent/Data.avd\n" "path=/nonexistent/Data.avd\npath.rel=avd/nope.avd\n" "path=/nonexistent/Data.avd\npath.rel=avd\n" \
    "path=$AVD\n" "path=$AVD/\n" "path=$H\n" "path=$SB/empty\n"; do
    beta_ini "$c" "" "認不出位置（${c:-空的 .ini}）"
    a_exists "$AVD/Alpha.avd" "認不出位置：AVD 整項不刪"
    a_log "$OUTFILE" "找不到要保留的 AVD 資料放在哪裡" "log：說明原因"
done
seed; chmod 000 "$AVD/Beta.ini"
run_script "$H" --apply --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
a_exists "$AVD/Alpha.avd" "要保留的 .ini 讀不到：AVD 整項不刪"
chmod 600 "$AVD/Beta.ini"

echo "[.ini 只在資料真的會被刪時才刪，預覽與實際一致]"
# ini_stays <說明>  Alpha 的 .ini 不刪，預覽也不列
ini_stays() {
    run_script "$H" --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
    a_nolog "$OUTFILE" "會清除 Android AVD Alpha" "預覽不列 .ini：$1"
    run_script "$H" --apply --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
    a_exists "$AVD/Alpha.ini" ".ini 留著：$1"
    a_log "$OUTFILE" "[SKIP] Android AVD：" "log 說明為什麼留著：$1"
}
seed; mkdir -p "$SB/avd data"; mv "$AVD/Alpha.avd" "$SB/avd data/a"; ln -s "$SB/avd data/a" "$AVD/Alpha.avd"
ini_stays "資料目錄是 symlink"
a_exists "$SB/avd data/a/config.ini" "資料目錄是 symlink：不跟進去刪"
seed; mv "$AVD/Alpha.avd" "$SB/avd data/ext.avd"; printf 'path=%s\n' "$SB/avd data/ext.avd" > "$AVD/Alpha.ini"
ini_stays "資料放在 ~/.android/avd 以外"
seed; rm -r "$AVD/Alpha.avd"; echo "path=/Volumes/cdmc-not-mounted/Alpha.avd" > "$AVD/Alpha.ini"
ini_stays "資料在沒掛載的外接碟"
seed; chmod 000 "$AVD/Alpha.ini"; ini_stays ".ini 讀不到"; chmod 600 "$AVD/Alpha.ini"
a_exists "$AVD/Alpha.avd" ".ini 讀不到：資料也留著"
seed; printf 'path=%s\n' "$AVD/Alpha.avd" > "$AVD/Beta.ini"
ini_stays "資料由要保留的 AVD 使用"
seed; run_script "$H" --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
a_log "$OUTFILE" "會清除 Android AVD Alpha 的 .ini" "一般情況：預覽列出 .ini"
seed; printf 'path=%s/\n' "$AVD/Alpha.avd" > "$AVD/Alpha.ini"
run_script "$H" --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
a_log "$OUTFILE" "會清除 Android AVD Alpha 的 .ini" "path= 結尾有斜線：預覽列出 .ini"
run_script "$H" --apply --simulators --keep-simulator Beta > "$OUTFILE" 2>&1
a_gone "$AVD/Alpha.ini" "path= 結尾有斜線：實際也刪 .ini"
a_gone "$AVD/Alpha.avd" "path= 結尾有斜線：資料刪除"

echo "[--keep-simulator 找不到：整類不清，其他類別照跑，exit 1]"
seed
run_script "$H" --apply --caches --simulators --keep-simulator Beta --keep-simulator beta > "$OUTFILE" 2>&1
a_eq "$?" 1 "exit 1"
a_eq "$(ran)" "caches" "只清 caches"
a_exists "$I/android-33/$G" "系統映像也不清"
a_log "$OUTFILE" "--keep-simulator 找不到：beta。" "log：指出是哪一個（大小寫不同也算找不到）"
a_log "$OUTFILE" "目前有：Alpha、Beta" "log：列出可用的名稱"

echo "[--keep-simulator：iOS 模擬器，假 xcrun]"
U1=11111111-2222-3333-4444-555555555555; U2=22222222-2222-3333-4444-555555555555; U3=33333333-2222-3333-4444-555555555555
U4=44444444-2222-3333-4444-555555555555
mkdir -p "$SB/iosbin"
for t in awk basename cut date dirname du env find getconf grep head id readlink sed sort tail tr wc; do
    for d in /usr/bin /bin; do [ ! -x "$d/$t" ] || { ln -s "$d/$t" "$SB/iosbin/$t"; break; }; done
done
cp "$SB/fakebin/pgrep" "$SB/iosbin/pgrep"
cat > "$SB/iosbin/xcrun" <<EOS
#!/bin/bash
echo "\$*" >> '$SB/xcrun.log'
[ "\$*" != 'simctl list devices' ] || { cat '$SB/list'; exit "\$(cat '$SB/list-rc')"; }
EOS
chmod +x "$SB/iosbin/xcrun"
cat > "$SB/list" <<EOS
== Devices ==
-- iOS 27.3 --
    iPhone 17e ($U1) (Shutdown) 
    iPad Pro (11-inch) ($U2) (Shutdown) 
-- Unavailable: com.apple.CoreSimulator.SimRuntime.iOS-26-0 --
    iPhone 17e ($U3) (Shutdown) (unavailable, runtime profile not found)
    iPhone 16 ($U4) (Shutdown) (unavailable, runtime profile not found)
EOS
echo 0 > "$SB/list-rc"
IOS_PATH="$SB/iosbin:/bin"
[ "$(env -i PATH="$IOS_PATH" /bin/bash -c 'command -v xcrun')" = "$SB/iosbin/xcrun" ] || die "xcrun 沒有解析到假工具"
for t in brew npm pnpm go dotnet dart flutter; do
    [ -z "$(env -i PATH="$IOS_PATH" /bin/bash -c "command -v $t")" ] || die "PATH 找得到真的 $t"
done
# ios [參數...]  外部指令開著跑，xcrun 的呼叫（扣掉查詢）存到 xcrun.log
ios() {
    sb_guard "$H"; : > "$SB/xcrun.log"
    env -i HOME="$H" PATH="$IOS_PATH" CODE_SIGN_CLONE_BASE="$SB/X" CLAUDE_TMP_DIR="$SB/claude tmp" LOG_DIR="$SB/logs" \
        /bin/bash "$SCRIPT" "$@" > "$OUTFILE" 2>&1
}
calls() { grep -v 'simctl list devices' "$SB/xcrun.log"; }
RT="simctl runtime delete --unusable
simctl runtime delete --outdated"
seed; ios --simulators --keep-simulator "iPhone 17e"
a_eq "$(calls)" "" "dry-run：沒有任何刪除呼叫"
a_log "$OUTFILE" "iOS 模擬器：保留 iPhone 17e（${U1}）" "dry-run：列出保留的"
ios --simulators
a_log "$OUTFILE" "iOS 模擬器：目前有 iPad Pro (11-inch)（${U2}）" "沒有保留清單：列出每一台的名稱與 UDID"
ios --simulators --keep-simulator "iPhone 17e"
a_log "$OUTFILE" "會執行 \`xcrun simctl delete ${U2}\` 清除 iOS 模擬器 iPad Pro (11-inch)" "dry-run：列出要刪的（名稱含括號）"
ios --apply --simulators --keep-simulator "iPhone 17e"
a_eq "$?" 0 "iOS：exit 0"
a_eq "$(calls)" "simctl delete $U2
simctl delete $U4
$RT" "名稱：同名的都保留，其餘用 UDID 逐台刪，不用 delete all"
a_empty_dir "$AVD" "只保留 iOS：AVD 全部刪"
seed; ios --apply --simulators --keep-simulator "$U3" --keep-simulator Alpha
a_eq "$(calls)" "simctl delete $U1
simctl delete $U2
simctl delete $U4
$RT" "UDID：只保留那一台"
a_exists "$AVD/Alpha.avd" "iOS 與 AVD 可以一起指定"
a_gone "$AVD/Beta.avd" "iOS 與 AVD 一起指定：其他 AVD 刪除"
ios --apply --basic --simulators --keep-simulator "$U3"
a_eq "$(calls | grep -c unavailable)" 0 "basic 不跑 delete unavailable：會刪到要保留的失效模擬器"
seed; ios --apply --simulators --keep-simulator "iPhone 17"
a_eq "$?" 1 "名稱只有部分相符：exit 1"
a_eq "$(calls)" "" "名稱只有部分相符：不刪任何模擬器與 runtime"
a_exists "$AVD/Alpha.avd" "名稱只有部分相符：AVD 也不刪"
echo 1 > "$SB/list-rc"
ios --apply --simulators --keep-simulator "iPhone 17e"
a_eq "$(calls)" "" "列不出 iOS 模擬器：不刪"
a_exists "$AVD/Alpha.avd" "列不出 iOS 模擬器：AVD 也不刪"

finish
