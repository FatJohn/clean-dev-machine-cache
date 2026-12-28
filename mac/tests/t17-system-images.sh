#!/bin/bash
# B 級的 Android system-images：同一種（tag/abi）只留最新版；AVD 在用的與預發行版保留；
# 有 AVD 讀不出映像時整項不刪；Android Studio／emulator／Gradle daemon 在跑時跳過。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/h"; I="$H/Library/Android/sdk/system-images"; A="$H/.android/avd"; G=google_apis/arm64-v8a
# 假 pgrep：真實機器上的 Gradle daemon 常駐，不換掉的話這支在開發機上幾乎都會略過。
# 只有 $SB/busy 的內容出現在 pattern 裡時才當成在跑。
printf '#!/bin/bash\n[ -s "%s" ] && case "$*" in *"$(cat "%s")"*) exit 0 ;; esac\nexit 1\n' "$SB/busy" "$SB/busy" > "$SB/fakebin/pgrep"
chmod +x "$SB/fakebin/pgrep"
for v in 29 33 34 35 36 36.1 37.2-beta3; do mkdir -p "$I/android-$v/$G"; done
mkdir -p "$I/android-30/google_apis_playstore/arm64-v8a" "$A/One.avd" "$A/gradle-managed/two.avd" "$SB/elsewhere/Three.avd" "$SB/img"
ln -s "$SB/img" "$I/android-28"
printf 'image.sysdir.1=system-images/android-33/%s/\n' "$G" > "$A/One.avd/config.ini"
printf 'image.sysdir.1 = system-images/android-34/%s\n' "$G" > "$A/gradle-managed/two.avd/config.ini"
printf 'image.sysdir.1=system-images/android-29/%s/\n' "$G" > "$SB/elsewhere/Three.avd/config.ini"
printf 'path=%s\n' "$A/One.avd" > "$A/One.ini"
printf 'path=%s\n' "$SB/elsewhere/Three.avd" > "$A/Three.ini"

OUTFILE="$SB/a.txt"
run_script "$H" --apply > "$OUTFILE" 2>&1
a_exists "$I/android-35/$G" "沒加 --include-caches：不動"
run_script "$H" --include-caches > "$OUTFILE" 2>&1
a_exists "$I/android-35/$G" "dry-run：保留"
a_log "$OUTFILE" "[DRY-RUN] 會清除 Android system-image 舊版本 android-35/$G" "dry-run log：列出舊版"

mkdir -p "$A/Broken.avd"
run_script "$H" --apply --include-caches > "$OUTFILE" 2>&1
a_exists "$I/android-35/$G" "有 AVD 讀不出映像：整項保留"
a_log "$OUTFILE" "讀不出這個 AVD 用哪個映像" "log：說明原因"
rmdir "$A/Broken.avd"
echo qemu-system > "$SB/busy"
run_script "$H" --apply --include-caches > "$OUTFILE" 2>&1
a_exists "$I/android-35/$G" "emulator 在跑：整項保留"
rm "$SB/busy"

run_script "$H" --apply --include-caches > "$OUTFILE" 2>&1
a_eq "$?" 0 "apply exit 0"
a_gone "$I/android-35/$G" "舊版 35 刪除"
a_gone "$I/android-36/$G" "36 比 36.1 舊，刪除"
a_exists "$I/android-36.1/$G" "最新的 36.1 保留"
a_exists "$I/android-33/$G" "AVD 在用的 33 保留"
a_exists "$I/android-34/$G" "gradle managed device 在用的 34 保留"
a_exists "$I/android-29/$G" "AVD 放在別處（.ini 的 path）在用的 29 保留"
a_exists "$I/android-37.2-beta3/$G" "預發行版保留"
a_exists "$I/android-30/google_apis_playstore/arm64-v8a" "另一種映像各自留最新"
finish
