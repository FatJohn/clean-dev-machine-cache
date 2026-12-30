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
# std_ini <名稱>  寫出 avdmanager 產生的 .ini 格式
std_ini() { printf 'avd.ini.encoding=UTF-8\npath=%s\npath.rel=avd/%s.avd\ntarget=android-33\n' "$AVD/$1.avd" "$1" > "$AVD/$1.ini"; }
# avd_seed  Alpha、Beta、Gam 三台都是標準格式
avd_seed() {
    seed; mkdir "$AVD/Gam.avd"; cp "$AVD/Beta.avd/config.ini" "$AVD/Gam.avd/config.ini"
    std_ini Alpha; std_ini Beta; std_ini Gam
}
avd_tree() { (cd "$AVD" && find . | sort); }
keep_beta() { run_script "$H" "$@" --simulators --keep-simulator Beta > "$OUTFILE" 2>&1; }
avd_seed; mkdir "$AVD/gradle-managed"; before=$(avd_tree)
keep_beta
a_eq "$(avd_tree)" "$before" "dry-run：不刪"
for n in Alpha Gam; do
    a_log "$OUTFILE" "[DRY-RUN] 會清除 Android AVD ${n}（" "dry-run：列出沒保留的 ${n}"
    a_log "$OUTFILE" "[DRY-RUN] 會清除 Android AVD ${n} 的 .ini" "dry-run：列出 ${n} 的 .ini"
done
a_nolog "$OUTFILE" "會清除 Android AVD Beta" "dry-run：不列要保留的"
keep_beta --apply
a_eq "$?" 0 "exit 0"
a_eq "$(avd_tree)" ".
./Beta.avd
./Beta.avd/config.ini
./Beta.ini
./gradle-managed" "只剩要保留的那台與不是 AVD 的目錄"
a_exists "$I/android-34/$G" "要保留的 AVD 用的映像保留"

avd_seed; mkdir "$AVD/Alpha.avd/locked"; : > "$AVD/Alpha.avd/locked/f"; chmod 500 "$AVD/Alpha.avd/locked"
keep_beta --apply
a_exists "$AVD/Alpha.ini" "資料沒刪掉：.ini 也留著"
chmod 700 "$AVD/Alpha.avd/locked"

echo "[有一台 AVD 不是標準格式：全部不動，並列出是哪一台]"
# odd <名稱> <說明>  呼叫前先把那一台弄成不標準；預覽與實際都不能刪任何 AVD
odd() {
    local before; before=$(avd_tree)
    keep_beta
    a_nolog "$OUTFILE" "會清除 Android AVD" "預覽不列任何 AVD：$2"
    keep_beta --apply
    a_eq "$(avd_tree)" "$before" "全部不動：$2"
    a_log "$OUTFILE" "[WARN] Android AVD：$1 不是標準格式" "log 指出是哪一台：$2"
}
PA="path=$AVD"
# 要保留的與沒保留的都試：前者會誤刪別名的資料，後者會留下孤兒
for n in Beta Alpha; do
    for c in "" "target=android-33\n" "$PA/Gam.avd\n" "$PA/Gam.avd/../$n.avd\n" "$PA/$n.avd/\n" "$PA/$n.avd \n" "$PA/$n.avd\r\n" \
        " $PA/$n.avd\n" "\0357\0273\0277$PA/$n.avd\n" "Path=$AVD/$n.avd\n" "path=\"$AVD/$n.avd\"\n" "path=\n$PA/$n.avd\n" \
        "$PA/$n.avd\n$PA/Gam.avd\n" "$PA/$n.avd\npath.rel=avd/Gam.avd\n" "path.rel=avd/$n.avd\n" \
        "path=/Volumes/cdmc-not-mounted/$n.avd\npath.rel=avd/$n.avd\n" "$PA\n" "$PA/$n.AVD\n" "$PA/$n.avd\nunknown=1\n" "$PA/$n.avd\nx" \
        "target=x\r$PA/Gam.avd\n$PA/$n.avd\n"; do
        avd_seed; printf '%b' "$c" > "$AVD/$n.ini"
        odd "$n.ini" "${n}.ini 是「${c}」"
    done
    avd_seed; rm -r "$AVD/$n.avd"; odd "$n.ini" "${n} 沒有 .avd"
    avd_seed; rm "$AVD/$n.avd/config.ini"; odd "$n.avd" "${n}.avd 沒有 config.ini"
    avd_seed; mv "$AVD/$n.avd" "$SB/real-$n"; ln -s "$SB/real-$n" "$AVD/$n.avd"; odd "$n.avd" "${n}.avd 是 symlink"
    a_exists "$SB/real-$n/config.ini" "symlink 指到的資料還在"
    avd_seed; mv "$AVD/$n.ini" "$SB/$n.ini"; ln -s "$SB/$n.ini" "$AVD/$n.ini"; odd "$n.ini" "${n}.ini 是 symlink"
    avd_seed; chmod 000 "$AVD/$n.ini"; odd "$n.ini" "${n}.ini 讀不到"; chmod 600 "$AVD/$n.ini"
done
avd_seed; rm "$AVD/Alpha.ini"; odd Alpha.avd "Alpha 沒有 .ini"
avd_seed; rm "$AVD/Beta.ini"; before=$(avd_tree); keep_beta --apply
a_eq "$?" 1 "要保留的沒有 .ini：算找不到這個名稱，exit 1"
a_eq "$(avd_tree)" "$before" "要保留的沒有 .ini：全部不動"
avd_seed; ln -s /nonexistent "$AVD/Gone.ini"; odd Gone.ini "多一個斷掉的 symlink"
avd_seed; printf '%s' "$PA/Alpha.avd" > "$AVD/Alpha.ini"; keep_beta --apply
a_gone "$AVD/Alpha.avd" "只有 path= 一行、結尾沒有換行：算標準格式"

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
