#!/bin/bash
# caches 的 Kotlin／Android 項目：keep_newest_versions 每組前綴只留最新版（.konan），
# 認不出版本的名稱（含 -RC1、-Beta2 這類結尾是數字的預發行版）與 symlink 一律保留；擁有者在跑時跳過。
# Android Studio 快取不分新舊版本，每個版本都只清 caches／index／tmp（t12 驗），不整個刪舊版本（LocalHistory 無法重建）。
# Kotlin LSP workspace 索引只清整個目錄 14 天內都沒有更新的，LSP 在跑時整項跳過。
# Robolectric 只清 ~/.m2 的 android-all 與 android-all-instrumented，其他 artifact 與 symlink 保留；擁有者在跑時跳過。
# 以及 basic 的只報告項目（AVD、Claude Code／Codex 對話紀錄）不刪任何東西。
# shellcheck source-path=SCRIPTDIR source=lib.sh
source "$(dirname "$0")/lib.sh"
sb_init
mkfakebin

H="$SB/h"; mkdir -p "$H"
K="$H/.konan"
G="$H/Library/Caches/Google"
WS="$H/Library/Caches/JetBrains/IntelliJServer/workspaces"
RL="$H/.m2/repository/org/robolectric"
setup() {
    mkdir -p "$RL/android-all-instrumented/15-robolectric-13954326-i7" "$RL/android-all-foo/1.0" \
        "$RL/robolectric/4.14" "$H/.m2/repository/tw/com/mylib/1.0" "$SB/elsewhere/android-all/14-robolectric-10818077"
    ln -sfn "$SB/elsewhere/android-all" "$RL/android-all"
    mkdir -p "$K/kotlin-native-prebuilt-macos-aarch64-1.9.23/bin" "$K/kotlin-native-prebuilt-macos-aarch64-1.10.1/bin" \
        "$K/kotlin-native-prebuilt-macos-aarch64-2.0.0/bin" "$K/kotlin-native-prebuilt-macos-x86_64-1.9.23/bin" \
        "$K/kotlin-native-prebuilt-macos-x86_64-1.8.0/bin" "$K/kotlin-native-prebuilt-macos-x86_64-1.10.0/bin" "$K/kotlin-native-prebuilt-macos-aarch64-2.1.0-RC/bin" \
        "$K/kotlin-native-prebuilt-macos-aarch64-2.0.20-Beta1/bin" "$K/kotlin-native-prebuilt-macos-aarch64-2.0.20-Beta2/bin" \
        "$K/kotlin-native-prebuilt-macos-aarch64-2.2.0-dev-1234/bin" "$K/kotlin-native-prebuilt-macos-aarch64-2.2.0-dev-1300/bin" \
        "$K/dependencies/llvm" "$SB/elsewhere/kotlin-native-prebuilt-macos-aarch64-0.9.0"
    ln -sfn "$SB/elsewhere/kotlin-native-prebuilt-macos-aarch64-0.9.0" "$K/kotlin-native-prebuilt-macos-aarch64-0.9.0"
    mkdir -p "$G/AndroidStudio2024.3.2/c" "$G/AndroidStudio2026.1.1/c" "$G/AndroidStudioPreview2026.1/c" "$G/AndroidStudioPreview2025.3/c" "$G/AndroidStudioPreview2025.3/caches/x" "$G/DriveFS/c"
    # old：整個目錄 15 天沒動；recent：深層檔案 13 天前更新；deep：只有深層檔案今天更新，第一層目錄是 30 天前
    mkdir -p "$WS/old/index/kotlin-server" "$WS/recent/index/kotlin-server" "$WS/deep/index/kotlin-server"
    touch "$WS/old/index/kotlin-server/f" "$WS/recent/index/kotlin-server/f" "$WS/deep/index/kotlin-server/f"
    ago 15d "$WS/old/index/kotlin-server/f" "$WS/old/index/kotlin-server" "$WS/old/index" "$WS/old"
    ago 13d "$WS/recent/index/kotlin-server/f"
    ago 15d "$WS/recent/index/kotlin-server" "$WS/recent/index" "$WS/recent"
    ago 30d "$WS/deep/index/kotlin-server" "$WS/deep/index" "$WS/deep"
    mkdir -p "$H/.android/avd/Pixel_10.avd" "$H/.claude/projects/p" "$H/.codex/sessions/2026"
    printf 'x' > "$H/.android/avd/Pixel_10.avd/userdata-qemu.img.qcow2"
}

echo "[dry-run 不刪]"
setup
OUTFILE="$SB/dry.txt"
run_script "$H" --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "dry-run exit 0"
a_exists "$K/kotlin-native-prebuilt-macos-aarch64-1.9.23" "dry-run：舊 Kotlin/Native 保留"
a_exists "$G/AndroidStudio2024.3.2" "dry-run：舊 Android Studio 快取保留"
a_exists "$WS/old" "dry-run：舊 workspace 索引保留"
a_exists "$RL/android-all-instrumented/15-robolectric-13954326-i7" "dry-run：Robolectric android-all 保留"
if any_real_busy gradle_daemon android_studio intellij; then
    skip "真實機器上 Gradle／Android Studio／IntelliJ 在跑，略過 dry-run 的 Robolectric log 斷言"
else
    a_log "$OUTFILE" "[DRY-RUN] 會清除 Robolectric android-all android-all-instrumented" "dry-run log：列出 Robolectric android-all"
fi
if any_real_busy gradle_daemon kotlin_daemon android_studio intellij; then
    skip "真實機器上 Gradle／Android Studio 在跑，略過 dry-run 的 Kotlin/Native log 斷言"
else
    a_log "$OUTFILE" "[DRY-RUN] 會清除 Kotlin/Native 工具鏈 舊版本 kotlin-native-prebuilt-macos-aarch64-1.9.23" "dry-run log：列出舊 Kotlin/Native"
fi
a_nolog "$OUTFILE" "Android Studio 快取 舊版本" "dry-run log：Android Studio 舊版本不列為整個刪除"

echo "[apply]"
OUTFILE="$SB/apply.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "apply exit 0"
if any_real_busy gradle_daemon kotlin_daemon android_studio intellij; then
    skip "真實機器上 Gradle／Android Studio 在跑，略過 Kotlin/Native 斷言"
    a_exists "$K/kotlin-native-prebuilt-macos-aarch64-1.9.23" "擁有者在跑：舊 Kotlin/Native 保留"
else
    a_gone "$K/kotlin-native-prebuilt-macos-aarch64-1.9.23" "Kotlin/Native aarch64 1.9.23 刪除"
    a_gone "$K/kotlin-native-prebuilt-macos-aarch64-1.10.1" "Kotlin/Native aarch64 1.10.1 刪除（依版本排序，不是字串排序）"
    a_exists "$K/kotlin-native-prebuilt-macos-aarch64-2.0.0" "aarch64 最新版 2.0.0 保留"
    a_exists "$K/kotlin-native-prebuilt-macos-x86_64-1.10.0" "x86_64 是另一組，最新版 1.10.0 保留（字串排序會選 1.9.23）"
    a_gone "$K/kotlin-native-prebuilt-macos-x86_64-1.9.23" "x86_64 舊版 1.9.23 刪除"
    a_gone "$K/kotlin-native-prebuilt-macos-x86_64-1.8.0" "x86_64 舊版 1.8.0 刪除"
    a_exists "$K/kotlin-native-prebuilt-macos-aarch64-2.1.0-RC" "認不出版本（RC）保留"
    a_exists "$K/kotlin-native-prebuilt-macos-aarch64-2.0.20-Beta1" "預發行版 Beta1 保留（結尾數字不是版本）"
    a_exists "$K/kotlin-native-prebuilt-macos-aarch64-2.0.20-Beta2" "預發行版 Beta2 保留"
    a_exists "$K/kotlin-native-prebuilt-macos-aarch64-2.2.0-dev-1234" "預發行版 dev-1234 保留"
    a_exists "$K/dependencies/llvm" "dependencies 保留"
    a_exists "$K/kotlin-native-prebuilt-macos-aarch64-0.9.0" "symlink 本身保留"
    a_exists "$SB/elsewhere/kotlin-native-prebuilt-macos-aarch64-0.9.0" "symlink 指向的目錄保留"
    a_log "$OUTFILE" "Kotlin/Native 工具鏈：保留最新版 kotlin-native-prebuilt-macos-aarch64-2.0.0" "log：保留 aarch64 最新版"
    a_log "$OUTFILE" "Kotlin/Native 工具鏈：無法辨識版本，保留 kotlin-native-prebuilt-macos-aarch64-2.1.0-RC" "log：RC 無法辨識"
fi
a_exists "$G/AndroidStudio2024.3.2/c" "Android Studio 舊版本不整個刪（只清 caches／index／tmp，t12 驗）"
a_exists "$G/AndroidStudio2026.1.1/c" "Android Studio 最新版不整個刪"
a_exists "$G/AndroidStudioPreview2025.3/c" "Android Studio Preview 舊版本不整個刪"
a_nolog "$OUTFILE" "Android Studio 快取 舊版本" "log：Android Studio 舊版本不列為整個刪除"
a_exists "$G/DriveFS/c" "Caches/Google 底下其他目錄不動"
if any_real_busy gradle_daemon android_studio intellij; then
    skip "真實機器上 Gradle／Android Studio／IntelliJ 在跑，略過 Robolectric 斷言"
    a_exists "$RL/android-all-instrumented" "擁有者在跑：Robolectric android-all 保留"
else
    a_gone "$RL/android-all-instrumented" "Robolectric android-all-instrumented 刪除"
    a_log "$OUTFILE" "已清除 Robolectric android-all android-all-instrumented" "log：清除 Robolectric android-all-instrumented"
fi
a_exists "$RL/robolectric/4.14" "Robolectric 其他 artifact 保留"
a_exists "$RL/android-all-foo/1.0" "名稱以 android-all 開頭的其他 artifact 保留"
a_exists "$H/.m2/repository/tw/com/mylib/1.0" ".m2 其他套件保留"
a_exists "$RL/android-all" "Robolectric android-all 是 symlink：本身保留"
a_exists "$SB/elsewhere/android-all/14-robolectric-10818077" "Robolectric symlink 指向的目錄保留"
if any_real_busy kotlin_lsp; then
    skip "真實機器上 Kotlin LSP 在跑，略過 workspace 索引斷言"
    a_exists "$WS/old" "擁有者在跑：舊 workspace 索引保留"
else
    a_gone "$WS/old" "15 天前的 workspace 索引刪除"
    a_exists "$WS/recent" "深層檔案 13 天前更新的 workspace 索引保留"
    a_exists "$WS/deep" "第一層目錄是舊的、深層檔案今天更新的 workspace 索引保留"
fi
a_exists "$H/.android/avd/Pixel_10.avd/userdata-qemu.img.qcow2" "只報告：AVD 不刪"
a_exists "$H/.claude/projects/p" "只報告：Claude Code 對話紀錄不刪"
a_exists "$H/.codex/sessions/2026" "只報告：Codex 對話紀錄不刪"
a_log "$OUTFILE" "[只報告] Android 模擬器 Pixel_10 — " "log：報告 AVD"
a_log "$OUTFILE" "[只報告] Claude Code 對話紀錄 — " "log：報告 Claude Code 對話紀錄"
a_log "$OUTFILE" "[只報告] Codex 對話紀錄 — " "log：報告 Codex 對話紀錄"

echo "[Kotlin LSP 在跑]"
setup
bash -c 'exec -a "/opt/kotlin-lsp/bin/intellij-''server --stdio" sleep 300' & P1=$!
BG_PIDS="$P1"
sleep 1
a_eq "$(pgrep -f 'intellij-''server' | grep -c -x "$P1")" 1 "pgrep -f intellij-server 看得到假 LSP"
OUTFILE="$SB/apply-lsp.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "[apply lsp] exit 0"
a_exists "$WS/old" "LSP 在跑：舊 workspace 索引保留"
a_log "$OUTFILE" "跳過 Kotlin LSP workspace 索引：Kotlin LSP 正在執行" "log：workspace 索引因 LSP 跳過"
kill "$P1" 2>/dev/null; wait 2>/dev/null; BG_PIDS=""

echo "[Kotlin compile daemon 在跑]"
setup
bash -c 'exec -a "java -cp x org.jetbrains.kotlin.daemon.KotlinCompile''Daemon" sleep 300' & P2=$!
BG_PIDS="$P2"
sleep 1
OUTFILE="$SB/apply-kdaemon.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "[apply kotlin daemon] exit 0"
a_exists "$K/kotlin-native-prebuilt-macos-aarch64-1.9.23" "Kotlin compile daemon 在跑：舊 Kotlin/Native 保留"
# 擁有者依序判斷，gradle_daemon 排在前面；真實的 Gradle daemon 在跑時 log 寫的是它，不是假 process
if any_real_busy gradle_daemon; then
    skip "真實機器上 Gradle daemon 在跑，略過 Kotlin compile daemon 的 log 斷言"
else
    a_log "$OUTFILE" "跳過 Kotlin/Native 舊版本：Kotlin compile daemon 正在執行" "log：Kotlin/Native 因 Kotlin compile daemon 跳過"
fi
kill "$P2" 2>/dev/null; wait 2>/dev/null; BG_PIDS=""

echo "[Gradle daemon 在跑]"
setup
bash -c 'exec -a "java -cp x org.gradle.launcher.daemon.bootstrap.Gradle''Daemon 9.8.2" sleep 300' & P4=$!
BG_PIDS="$P4"
sleep 1
OUTFILE="$SB/apply-gradle.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "[apply gradle daemon] exit 0"
a_exists "$RL/android-all-instrumented/15-robolectric-13954326-i7" "Gradle daemon 在跑：Robolectric android-all 保留"
a_log "$OUTFILE" "跳過 Robolectric android-all：Gradle daemon 正在執行" "log：Robolectric 因 Gradle daemon 跳過"
kill "$P4" 2>/dev/null; wait 2>/dev/null; BG_PIDS=""

echo "[Android Studio Preview 在跑]"
setup
bash -c 'exec -a "/Applications/Android Studio Pre''view.app/Contents/MacOS/studio" sleep 300' & P3=$!
BG_PIDS="$P3"
sleep 1
OUTFILE="$SB/apply-preview.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "[apply preview] exit 0"
a_exists "$G/AndroidStudioPreview2025.3/caches/x" "Preview 在跑：Android Studio 快取的 caches 不清"
a_log "$OUTFILE" "跳過 Android Studio 快取 AndroidStudioPreview2025.3：Android Studio 正在執行" "log：Android Studio 快取因 Preview 跳過"
a_exists "$RL/android-all-instrumented/15-robolectric-13954326-i7" "Android Studio 在跑：Robolectric android-all 保留"
if any_real_busy gradle_daemon; then
    skip "真實機器上 Gradle daemon 在跑，略過 Robolectric 的 log 斷言"
else
    a_log "$OUTFILE" "跳過 Robolectric android-all：Android Studio 正在執行" "log：Robolectric 因 Android Studio 跳過"
fi
kill "$P3" 2>/dev/null; wait 2>/dev/null; BG_PIDS=""

# as_cache <假 process 的命令列>  那個 process 在跑時 dry-run，把 Android Studio 快取那幾行存到 as.txt。
#   pgrep 換成「真的 pgrep，但只看這個假 process」，不受真實機器上的 Android Studio 影響
as_cache() {
    bash -c 'exec -a "$0" sleep 300' "$1" & P3=$!
    BG_PIDS="$P3"
    printf '#!/bin/bash\n/usr/bin/pgrep "$@" | grep -qx %s\n' "$P3" > "$SB/fakebin/pgrep"
    chmod +x "$SB/fakebin/pgrep"
    sleep 1
    run_script "$H" --preset standard 2>&1 | grep "Android Studio 快取 AndroidStudioPreview2025.3" > "$SB/as.txt"
    kill "$P3" 2>/dev/null; wait "$P3" 2>/dev/null; BG_PIDS=""
    rm "$SB/fakebin/pgrep"
}
echo "[哪些 process 算 Android Studio]"
setup
AS="/Applications/Android Studio"; AS="$AS.app/Contents"
for c in "$AS/jbr/Contents/Home/bin/java --add-opens=java.base/java.lang=ALL-UNNAMED -cp x Main" "/bin/sh $AS/bin/inspect.sh" "$AS/bin/../MacOS/studio inspect" "$HOME/Applications/Android Studio Preview.app/Contents/MacOS/studio" \
    "/x/tmp/patch-update/jre/bin/java -cp /x/patch.jar -Djava.io.tmpdir=/x/tmp com.intellij.updater.Runner install $AS"; do
    as_cache "$c"
    a_log "$SB/as.txt" "會跳過 Android Studio 快取 AndroidStudioPreview2025.3：Android Studio 正在執行" "算：${c}"
done
as_cache "npm exec some-mcp@latest HOME=/Users/x PATH=/usr/bin:$AS/jbr/Contents/Home/bin:/bin"
a_log "$SB/as.txt" "[DRY-RUN] 會清除 Android Studio 快取 AndroidStudioPreview2025.3/caches" "不算：只有 PATH 提到路徑"

echo "[IntelliJ IDEA 在跑]"
setup
bash -c 'exec -a "/Applications/IntelliJ IDEA CE''.app/Contents/MacOS/idea" sleep 300' & P5=$!
BG_PIDS="$P5"
sleep 1
OUTFILE="$SB/apply-idea.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "[apply idea] exit 0"
a_exists "$RL/android-all-instrumented/15-robolectric-13954326-i7" "IntelliJ 在跑：Robolectric android-all 保留"
if any_real_busy gradle_daemon android_studio; then
    skip "真實機器上 Gradle daemon／Android Studio 在跑，略過 Robolectric 的 IntelliJ log 斷言"
else
    a_log "$OUTFILE" "跳過 Robolectric android-all：IntelliJ IDEA 正在執行" "log：Robolectric 因 IntelliJ 跳過"
fi
kill "$P5" 2>/dev/null; wait 2>/dev/null; BG_PIDS=""

echo "[org/robolectric 本身是 symlink]"
setup
mkdir -p "$SB/elsewhere/rl/android-all-instrumented/16-robolectric-13921718-i7"
rm -rf "$RL"
ln -sfn "$SB/elsewhere/rl" "$RL"
OUTFILE="$SB/apply-rl-link.txt"
run_script "$H" --apply --preset standard > "$OUTFILE" 2>&1
a_eq "$?" 0 "[apply rl symlink] exit 0"
if any_real_busy gradle_daemon android_studio intellij; then
    skip "真實機器上 Gradle／Android Studio／IntelliJ 在跑，略過 org/robolectric symlink 斷言"
else
    a_exists "$SB/elsewhere/rl/android-all-instrumented/16-robolectric-13921718-i7" "org/robolectric 是 symlink：指向的內容保留"
    a_log "$OUTFILE" "是 symlink，為安全起見略過：Robolectric android-all" "log：org/robolectric symlink 略過"
fi
rm -f "$RL"

finish
