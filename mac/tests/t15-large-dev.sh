#!/bin/bash
# --large-dev：只列不刪；每一類的判斷與依據、門檻、排序、前 15 名、另存 TSV、量不到時要說出來、只能單獨執行。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin
H="$SB/h"; CT="$SB/claude tmp"; SDK="$H/Library/Android/sdk"; G=google_apis/arm64-v8a; OUTFILE="$SB/out.txt"; T="$SB/r.tsv"
# 假 du：大小取自目錄裡的 .kb，有 .bad 時照樣印大小但回 1（像真的 du 讀不到子目錄）
# shellcheck disable=SC2016  # $2 是寫進假 du 的內容，不在這裡展開
printf '%s\n' '#!/bin/bash' 'echo "$(cat "$2/.kb" 2>/dev/null || echo 0)	$2"' '[ ! -e "$2/.bad" ]' > "$SB/fakebin/du"
chmod +x "$SB/fakebin/du"
# big <KB> <目錄>
big() { mkdir -p "$2"; echo "$1" > "$2/.kb"; }
# verdict <目錄>  TSV 裡這個路徑的「大小 判斷」
verdict() { awk -F'\t' -v p="$1" '$5 == p {print $1, $2}' "$T"; }
# report  另存 TSV 重跑一次
report() { rm -f "$T"; run_script "$H" --large-dev --output "$T" > "$OUTFILE" 2>&1; }

mkdir -p "$H/.claude/sessions" "$H/.claude/projects/p" "$H/.android/avd/One.avd" "$SB/work/app/gradle/wrapper" "$SB/work/app/build"
sleep 600 & LIVE=$!; BG_PIDS="$LIVE"
printf '{"pid": %s, "sessionId": "aaaa-1", "entrypoint": "cli"}\n' "$LIVE" > "$H/.claude/sessions/1.json"
for p in aaaa-1:111 ended-2:222 ended-3:333 ended-5:555 ended-6:666; do
    printf '{"snapshot":{"scratchpadDirectory":"/private/tmp/claude-501/s/%s/scratchpad"}}\n' "${p#*:}" > "$H/.claude/projects/p/${p%:*}.jsonl"
done
n=900000
for p in 111 222 333 444 .cleaning-555 666; do big "$n" "$CT/s/$p"; n=$((n - 1024)); done
ago 30d "$CT"/s/{111,222,444,.cleaning-555,666}/.kb "$CT"/s/{111,222,444,.cleaning-555,666}
(cd "$CT/s/666" && exec sleep 600) & BG_PIDS="$BG_PIDS $!"
big 204800 "$H/.gradle/caches/9.9"; big 102400 "$H/.gradle/caches/edge"; big 102399 "$H/.gradle/caches/small"
big 300000 "$H/.gradle/wrapper/dists/gradle-9.9-all"; big 300000 "$H/.gradle/wrapper/dists/gradle-9.9.1-all"
big 300000 "$H/.gradle/wrapper/dists/gradle-9.8-bin"
big 400000 "$SDK/ndk/28.2.13676358"; big 400000 "$SDK/ndk/27.0.12077973"
for v in 33 34 36 37-beta1; do big 500000 "$SDK/system-images/android-$v/$G"; touch "$SDK/system-images/android-$v/$G/system.img"; done
printf 'image.sysdir.1=system-images/android-33/%s/\n' "$G" > "$H/.android/avd/One.avd/config.ini"
echo 'distributionUrl=https\://services.gradle.org/distributions/gradle-9.9-all.zip' > "$SB/work/app/gradle/wrapper/gradle-wrapper.properties"
mkdir -p "$SB/work/b"; echo 'distributionUrl=gradle-9.8-bin.zip' > "$SB/work/b/gradle-wrapper.properties"
echo 'ndkVersion = "28.2.13676358"' > "$SB/work/app/build.gradle.kts"
echo 'ndkVersion = "27.0.12077973"' > "$SB/work/app/build/build.gradle"   # 建置產物裡的不算

echo "[每一類的判斷]"
before=$(find "$H" "$CT" "$SB/work" | sort | shasum)
LCA=en_US.UTF-8
CPD="$SB/work"
report
a_eq "$?" 0 "exit 0"
a_eq "$(find "$H" "$CT" "$SB/work" | sort | shasum)" "$before" "什麼都沒刪"
a_eq "$(verdict "$CT/s/111")" "878 保留" "session 還開著：保留"
a_eq "$(verdict "$CT/s/222")" "877 可刪" "session 已結束且閒置：可刪"
a_eq "$(verdict "$CT/s/333")" "876 保留" "1 天內動過：保留"
a_eq "$(verdict "$CT/s/444")" "875 自行確認" "查不到所屬 session：自行確認"
a_eq "$(verdict "$CT/s/.cleaning-555")" "874 可刪" "上次刪到一半留下的也列出"
a_eq "$(verdict "$CT/s/666")" "873 保留" "有程式在用：保留"
a_eq "$(verdict "$H/.gradle/wrapper/dists/gradle-9.8-bin")" "292 保留" "-bin 的發行版也認得"
a_nolog "$OUTFILE" "basic" "不連帶跑 各類別"
a_eq "$(verdict "$H/.gradle/caches/9.9")" "200 可刪" "Gradle 快取：可刪"
a_eq "$(verdict "$H/.gradle/caches/edge")" "100 可刪" "剛好 100 MiB 列入"
a_eq "$(verdict "$H/.gradle/caches/small")" "" "不到 100 MiB 不列"
a_eq "$(verdict "$H/.gradle/wrapper/dists/gradle-9.9-all")" "292 保留" "專案用到的 Gradle：保留"
a_eq "$(verdict "$H/.gradle/wrapper/dists/gradle-9.9.1-all")" "292 自行確認" "專案沒寫到的 Gradle：自行確認"
a_eq "$(verdict "$SDK/ndk/28.2.13676358")" "390 保留" "專案用到的 NDK：保留"
a_eq "$(verdict "$SDK/ndk/27.0.12077973")" "390 自行確認" "只出現在 build/ 的 NDK：自行確認"
a_log "$T" "專案有用到：$SB/work/app/build.gradle.kts" "依據寫出是哪個檔案"
a_eq "$(verdict "$SDK/system-images/android-33/$G")" "488 保留" "AVD 在用的映像：保留"
a_eq "$(verdict "$SDK/system-images/android-34/$G")" "488 可刪" "舊版又沒人用的映像：可刪"
a_log "$T" "也沒有 AVD 在用；--simulators --apply 會刪" "映像的依據寫的是真的會刪它的指令"
a_log "$T" "--caches --apply 會連同整個 caches 一起刪" "Gradle 快取的依據寫的是真的會刪它的指令"
a_eq "$(verdict "$SDK/system-images/android-36/$G")" "488 保留" "最新的映像：保留"
a_eq "$(verdict "$SDK/system-images/android-37-beta1/$G")" "488 自行確認" "預發行版映像：自行確認"

mkdir -p "$H/.android/avd/Beta.avd"
printf 'image.sysdir.1=system-images/android-37-beta1/%s/\n' "$G" > "$H/.android/avd/Beta.avd/config.ini"
report
a_eq "$(verdict "$SDK/system-images/android-37-beta1/$G")" "488 保留" "AVD 在用的預發行版：保留"
rm -r "$H/.android/avd/Beta.avd"

echo "[排序與前 15 名]"
a_eq "$(sed 1d "$T" | cut -f1 | sort -nr | paste -sd, -)" "$(sed 1d "$T" | cut -f1 | paste -sd, -)" "TSV 由大到小"
a_eq "$(sed 1d "$T" | grep -c .)" 17 "TSV 列出全部"
a_eq "$(grep -cE '\[(可刪|保留|自行確認)\]' "$OUTFILE")" 15 "畫面最多 15 個"
a_log "$OUTFILE" "共 17 個" "畫面寫出總數"

echo "[檔案]"
echo mine > "$T"
run_script "$H" --large-dev --output "$T" > "$OUTFILE" 2>&1
a_eq "$?" 1 "檔案已存在：exit 1"
a_eq "$(cat "$T")" mine "已存在的檔案不覆蓋"
a_nolog "$OUTFILE" "只列不刪" "檔案已存在就不開始掃描"
run_script "$H" --large-dev --output "$SB/nodir/x.tsv" > "$OUTFILE" 2>&1
a_eq "$?" 1 "資料夾不存在：exit 1"
a_nolog "$OUTFILE" "只列不刪" "不能寫就不開始掃描"

echo "[判斷不了就不說可刪]"
printf 'broken' > "$H/.claude/sessions/4.json"
CPD=""
mkdir -p "$H/.android/avd/Broken.avd"
report
a_eq "$(verdict "$CT/s/222")" "877 自行確認" "登記檔讀不懂：自行確認"
a_eq "$(verdict "$H/.gradle/wrapper/dists/gradle-9.9-all")" "292 自行確認" "沒設 CLEAN_PROJECT_DIRS：自行確認"
a_log "$T" "沒有設 CLEAN_PROJECT_DIRS" "依據說明原因"
a_eq "$(verdict "$SDK/system-images/android-34/$G")" "488 自行確認" "有 AVD 讀不出映像：自行確認"
rm "$H/.claude/sessions/4.json"; rmdir "$H/.android/avd/Broken.avd"
# unfinished <說明>  專案沒查完時，沒找到引用的不能寫成「沒寫到這版」
unfinished() { report; a_log "$T" "專案沒有查完" "$1：依據說明沒有查完"; a_nolog "$T" "沒寫到這版" "$1：不說沒寫到"; }
CPD="$SB/work:$SB/nope"; unfinished "有不存在的專案目錄"
CPD="$SB/work:$H"; unfinished "專案目錄是 HOME"
mkdir -p "$H/Library/proj"; CPD="$SB/work:$H/Library/proj"; unfinished "專案目錄在 ~/Library 底下"
CPD="$SB/work"
chmod 000 "$SB/work/app/build.gradle.kts"; unfinished "設定檔讀不到"; chmod 600 "$SB/work/app/build.gradle.kts"
mkdir "$SB/work/locked"; chmod 000 "$SB/work/locked"; unfinished "專案子目錄讀不到"; chmod 700 "$SB/work/locked"
CPD=""
sed 's|/usr/sbin/lsof|/usr/bin/false|' "$SCRIPT" > "$SB/nolsof.sh"
REAL_SCRIPT="$SCRIPT"; SCRIPT="$SB/nolsof.sh"; report; SCRIPT="$REAL_SCRIPT"
a_eq "$(verdict "$CT/s/222")" "877 自行確認" "lsof 沒有輸出：自行確認"
# 量大小的途中 resume：假 du 量到 444 時才登記 222
printf '%s\n' '#!/bin/bash' "case \"\$2\" in */444) printf '{\"pid\": $LIVE, \"sessionId\": \"ended-2\", \"entrypoint\": \"cli\"}' > '$H/.claude/sessions/2.json' ;; esac" "exec '$SB/fakebin/du.real' \"\$@\"" > "$SB/du.resume"
mv "$SB/fakebin/du" "$SB/fakebin/du.real"; mv "$SB/du.resume" "$SB/fakebin/du"; chmod +x "$SB/fakebin/du"
report
a_eq "$(verdict "$CT/s/222")" "877 保留" "量大小途中 resume：保留"
mv "$SB/fakebin/du.real" "$SB/fakebin/du"; rm "$H/.claude/sessions/2.json"

echo "[量不到、讀不到要說出來]"
touch "$H/.gradle/caches/small/.bad" "$H/.gradle/caches/9.9/.bad"
big 900000 "$H/.gradle/caches/odd name"
mv "$SDK/ndk" "$SB/ndk"; ln -s "$SB/ndk" "$SDK/ndk"; chmod 000 "$H/.gradle/wrapper/dists"
report
chmod 700 "$H/.gradle/wrapper/dists"
a_log "$OUTFILE" "無法完整量測，沒有列入：$H/.gradle/caches/small" "量不完整又不到門檻：提醒"
a_log "$T" "有讀不到的內容，實際更大" "量不完整但到門檻：依據註明"
a_log "$OUTFILE" "名稱含特殊字元" "特殊名稱：提醒"
a_log "$OUTFILE" "沒有檢查：$SDK/ndk" "根目錄是 symlink：提醒"
a_log "$OUTFILE" "讀不到，沒有檢查：$H/.gradle/wrapper/dists" "根目錄讀不到：提醒"

mv "$SDK/system-images/android-34" "$SB/img34"; ln -s "$SB/img34" "$SDK/system-images/android-34"
chmod 000 "$SDK/system-images/android-33" "$H/.gradle"
mv "$CT" "$SB/ct"; ln -s "$SB/ct" "$CT"
report
chmod 700 "$SDK/system-images/android-33" "$H/.gradle"
a_eq "$(verdict "$SDK/system-images/android-34/$G")" "" "中間層是 symlink 的映像：不標可刪"
a_log "$OUTFILE" "是 symlink，沒有檢查：$SDK/system-images/android-34" "中間層是 symlink：提醒"
a_log "$OUTFILE" "讀不到，沒有檢查：$SDK/system-images/android-33" "中間層讀不到：提醒"
a_log "$OUTFILE" "Gradle 快取：讀不到，沒有檢查：$H/.gradle" "上層讀不到：提醒"
a_log "$OUTFILE" "CLAUDE_TMP_DIR 是 symlink" "暫存目錄是 symlink：提醒"
a_nolog "$T" "Claude scratchpad" "暫存目錄是 symlink：不列"
rm "$CT"; mv "$SB/ct" "$CT"
mv "$H/.gradle/caches/edge" "$SB/edge"; ln -s "$SB/edge" "$H/.gradle/caches/edge"
mv "$SDK" "$SB/sdk"; ln -s "$SB/sdk" "$SDK"
report
a_log "$OUTFILE" "是 symlink，沒有檢查：$H/.gradle/caches/edge" "子目錄是 symlink：提醒"
a_log "$OUTFILE" "經過 symlink，沒有檢查：$SDK/system-images" "上層是 symlink：提醒"

echo "[只能單獨執行]"
CPD="$SB/work"
for a in --apply --basic --caches --simulators "--preset light" --projects "--projects $SB/work" "--stale-days 9"; do
    # shellcheck disable=SC2086  # 旗標與值要拆成兩個參數
    run_script "$H" --large-dev $a > "$OUTFILE" 2>&1
    a_eq "$?" 2 "並用 ${a%% *}：exit 2"
done
run_script "$H" --large-dev --projects "" > "$OUTFILE" 2>&1; a_eq "$?" 2 "並用空的 --projects：exit 2"
run_script "$H" --output "$SB/x.tsv" > "$OUTFILE" 2>&1; a_eq "$?" 2 "單獨用 --output：exit 2"
run_script "$H" --large-dev --output > "$OUTFILE" 2>&1; a_eq "$?" 2 "--output 沒給檔名：exit 2"
run_script "$H" --large-dev --output --apply > "$OUTFILE" 2>&1; a_eq "$?" 2 "--output 後面接旗標：exit 2"
finish
