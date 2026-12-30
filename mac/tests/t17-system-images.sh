#!/bin/bash
# --simulators 的 Android system-images：同一種（tag/abi）只留最新版；AVD 在用的與預發行版保留；
# 有 AVD 讀不出映像時整項不刪；Android Studio／emulator／Gradle daemon 在跑時跳過。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/h"; I="$H/Library/Android/sdk/system-images"; A="$H/.android/avd"; G=google_apis/arm64-v8a
# 假 pgrep：真實機器上的 Gradle daemon 常駐，不換掉的話這支在開發機上幾乎都會略過。
# 只有 $SB/busy 的內容出現在 pattern 裡時才當成在跑。
# shellcheck disable=SC2016  # $* 與 $(cat) 是寫進假 pgrep 的內容，不在這裡展開
printf '#!/bin/bash\n[ -s "%s" ] && case "$*" in *"$(cat "%s")"*) exit 0 ;; esac\nexit 1\n' "$SB/busy" "$SB/busy" > "$SB/fakebin/pgrep"
chmod +x "$SB/fakebin/pgrep"
for v in 29 33 34 35 36 36.1 37.2-beta3; do mkdir -p "$I/android-$v/$G"; done
mkdir -p "$I/android-30/google_apis_playstore/arm64-v8a" "$A/One.avd" "$A/gradle-managed/two.avd" "$SB/elsewhere/Three.avd" "$SB/img"
for d in "$I"/android-*/*/*; do touch "$d/system.img"; done
mkdir -p "$I/android-37/$G"              # 沒有 system.img：安裝不完整
ln -s "$SB/img" "$I/android-28"
printf 'image.sysdir.1=system-images/android-33/%s/\n' "$G" > "$A/One.avd/config.ini"
printf 'image.sysdir.1 = system-images/android-34/%s\n' "$G" > "$A/gradle-managed/two.avd/config.ini"
printf 'image.sysdir.1=system-images/android-29/%s/\n' "$G" > "$SB/elsewhere/Three.avd/config.ini"
printf 'path=%s\n' "$A/One.avd" > "$A/One.ini"
printf 'path=%s\n' "$SB/elsewhere/Three.avd" > "$A/Three.ini"

# --simulators 會連 AVD 一起清，所以每次 --apply 之後都從備份放回來，下一個案例才有 AVD 可以判斷
cp -R "$A" "$SB/avd-backup"
restore_avds() { mkdir -p "$A"; cp -R "$SB/avd-backup/" "$A/"; }

OUTFILE="$SB/a.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$I/android-35/$G" "沒加 --simulators：不動"
run_script "$H" --simulators > "$OUTFILE" 2>&1
a_exists "$I/android-35/$G" "dry-run：保留"
a_log "$OUTFILE" "[DRY-RUN] 會清除 Android system-image 舊版本 android-35/$G" "dry-run log：列出舊版"

mkdir -p "$A/Broken.avd"
run_script "$H" --apply --simulators > "$OUTFILE" 2>&1
a_exists "$I/android-35/$G" "有 AVD 讀不出映像：整項保留"
a_log "$OUTFILE" "讀不出這個 AVD 用哪個映像" "log：說明原因"
[ ! -d "$A/Broken.avd" ] || rmdir "$A/Broken.avd"
restore_avds
for v in qemu-system GradleDaemon 'Android Studio'; do
    printf '%s' "$v" > "$SB/busy"
    run_script "$H" --apply --simulators > "$OUTFILE" 2>&1
    a_exists "$I/android-35/$G" "${v} 在跑：整項保留"
    restore_avds
done
rm "$SB/busy"

echo "[讀不到 AVD 不等於沒有 AVD]"
# kept <說明>  apply 一次，AVD 在用的 33 與沒人用的 35 都要在（整項略過）
kept() { run_script "$H" --apply --simulators > "$OUTFILE" 2>&1; a_exists "$I/android-33/$G" "$1"; a_exists "$I/android-35/$G" "$1：整項略過"; a_log "$OUTFILE" "讀不到 AVD 設定" "log：說明原因"; }
chmod 000 "$A"; kept "avd 目錄讀不到"; chmod 700 "$A"; restore_avds
chmod 000 "$H/.android"; kept ".android 讀不到"; chmod 700 "$H/.android"; restore_avds
chmod 000 "$A/Three.ini"; kept ".ini 讀不到"; [ ! -e "$A/Three.ini" ] || chmod 600 "$A/Three.ini"; restore_avds
mv "$A" "$SB/ext"; ln -s "$SB/nope" "$A"; kept "avd 是斷掉的 symlink"; rm "$A"; mv "$SB/ext" "$A"
# with_env <變數=值>  dry-run；另一個位置的 AVD 用 35
with_env() { env -i "$1" HOME="$H" PATH="$SB/fakebin:/usr/bin:/bin" CODE_SIGN_CLONE_BASE="$SB/X" CLAUDE_TMP_DIR="$SB/claude tmp" LOG_DIR="$SB/logs" DISABLE_TOOL_COMMANDS=true /bin/bash "$SCRIPT" --simulators > "$OUTFILE" 2>&1; }
E="$SB/env"
for v in ANDROID_AVD_HOME:. ANDROID_USER_HOME:avd ANDROID_EMULATOR_HOME:avd ANDROID_SDK_HOME:avd ANDROID_SDK_HOME:.android/avd ANDROID_PREFS_ROOT:.android/avd; do
    rm -rf "${E:?}"; mkdir -p "$E/${v#*:}/Five.avd"
    printf 'image.sysdir.1=system-images/android-35/%s/\r\n' "$G" > "$E/${v#*:}/Five.avd/config.ini"
    with_env "${v%%:*}=$E"
    a_log "$OUTFILE" "有 AVD 在用，保留 android-35/$G" "${v} 的 AVD 在用的保留（CRLF 行尾也讀得出）"
done
with_env "ANDROID_AVD_HOME=$SB/nope"
a_log "$OUTFILE" "讀不到 AVD 設定" "ANDROID_AVD_HOME 指到不存在的目錄：整項略過"

mv "$A" "$SB/ext"; ln -s "$SB/ext" "$A"   # avd 搬到別處、原位置是 symlink，下面的 apply 照樣要認得

run_script "$H" --apply --simulators > "$OUTFILE" 2>&1
a_eq "$?" 0 "apply exit 0"
a_gone "$I/android-35/$G" "舊版 35 刪除"
a_gone "$I/android-36/$G" "36 比 36.1 舊，刪除"
a_exists "$I/android-36.1/$G" "最新的 36.1 保留"
a_exists "$I/android-33/$G" "AVD 在用的 33 保留"
a_exists "$I/android-34/$G" "gradle managed device 在用的 34 保留"
a_exists "$I/android-29/$G" "AVD 放在別處（.ini 的 path）在用的 29 保留"
a_exists "$I/android-37.2-beta3/$G" "預發行版保留"
a_exists "$I/android-37/$G" "安裝不完整的保留，也不算最新版"
a_exists "$I/android-30/google_apis_playstore/arm64-v8a" "另一種映像各自留最新"
finish
