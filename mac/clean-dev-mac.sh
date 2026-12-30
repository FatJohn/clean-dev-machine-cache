#!/bin/bash

# macOS 開發機暫存清理 Script
#
# 開發機上隨時可能有人正在用 Xcode／Chrome／Android Studio，所以每個項目都先確認擁有者 app 沒在跑。
#
# 預設只報告（dry-run），加 --apply 才真的刪。分四類，指定哪一類就只清哪一類，可以疊加：
#   basic（--basic，都沒指定時的預設）  沒有副作用，或只是重建成本；函式名稱以 tier_a_ 開頭
#   caches（--caches）          套件／瀏覽器／IDE 快取與舊版工具鏈，清了要重新下載或重建；tier_b_
#   projects（--projects [DIR]） 專案內久未動過的 build/、.dart_tool 與 node_modules；run_tier_c
#   simulators（--simulators）   iOS 模擬器與 Android AVD（含裡面的資料）、無法使用或已過時的模擬器 runtime、
#                               舊版 Android system-images；tier_d_
#
# 忙碌判斷：每個項目宣告自己的「擁有者 app」，該 app 還在跑就逐項跳過，不等待。
#
# 刻意不清（手動步驟見 docs/disk-space-knowledge.md）：垃圾桶、Android NDK、
# 仍可使用且沒有更新版本的 iOS simulator runtime、Claude desktop VM、Chrome 裝置端 AI 模型、Docker、~/Library/Application Support 的 app 資料、
# Time Machine 本機快照、Xcode Archives。
#
# Date: 2026-09-24

set -uo pipefail

# ============================================================
# 設定（每一項都可用同名環境變數覆寫）
# ============================================================
LOG_DIR="${LOG_DIR:-${HOME:-}/logs/clean-dev-mac}"
KEEP_LOGS_DAYS="${KEEP_LOGS_DAYS:-30}"

# 不走 HOME 的路徑：沙盒測試時一定要覆寫，否則會動到真實路徑
if [ -z "${CODE_SIGN_CLONE_BASE:-}" ]; then
    _user_temp="$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null)"
    if [ -n "$_user_temp" ]; then
        CODE_SIGN_CLONE_BASE="$(dirname "$_user_temp")/X"
    else
        CODE_SIGN_CLONE_BASE=""
    fi
fi
CLAUDE_TMP_DIR="${CLAUDE_TMP_DIR:-/private/tmp/claude-$(id -u)}"
CLAUDE_TMP_DAYS="${CLAUDE_TMP_DAYS:-1}"
# 專案放哪裡每個人不同，所以沒有預設值；加 --projects（不帶目錄）或 --preset full 才會用到
CLEAN_PROJECT_DIRS="${CLEAN_PROJECT_DIRS:-}"

# true = 不執行任何外部清理指令（simctl、brew、npm、pnpm、go、dotnet、dart pub cache gc），只記錄；
#        也不透過 PATH／預設安裝位置找 Flutter SDK，只認明確設定的 FLUTTER_ROOT
DISABLE_TOOL_COMMANDS="${DISABLE_TOOL_COMMANDS:-false}"

LARGE_DEV=false
OUTPUT_FILE=""
STALE_SET=false
DRY_RUN=true
DO_BASIC=false
DO_CACHES=false
DO_SIMULATORS=false
DO_PROJECTS=false
PRESET_FULL=false
PROJECTS_GIVEN=false
KEEP_SIMULATORS=""    # --keep-simulator 的名稱，一行一個
PROJECT_DIRS=""
STALE_DAYS=30

# ============================================================
# 參數
# ============================================================
usage() {
    cat <<'EOF'
用法: clean-dev-mac.sh [選項]

預設只報告會清什麼、可釋放多少（dry-run），不刪任何東西。

  --large-dev          單獨執行，只列不刪：Claude、Gradle、Android SDK 裡至少 100 MiB 的目錄，
                       每一個標出能不能刪與依據，畫面印最大的 15 個；有設 CLEAN_PROJECT_DIRS 時，
                       會找裡面的專案有沒有用到各版 Gradle 與 NDK
  --output FILE        搭配 --large-dev，把全部結果另存成 TSV（可用 Numbers／Excel 開）；檔案已存在就不執行
  --apply              真的刪除

清哪些（指定哪一類就只清哪一類，可以疊加；都沒指定等於 --preset light）：
  --basic              用過的殘留：瀏覽器簽章副本、Xcode 建置產物、失效的 iOS 模擬器、CLI 舊版本與暫存等
  --caches             套件管理器、瀏覽器與 IDE 快取、舊版工具鏈（清了會重新下載或重建索引）
  --simulators         所有 iOS 模擬器與 Android AVD，含裡面的 app 與資料；無法使用或已有更新版本的
                       模擬器 runtime；沒有 AVD 在用的舊版 Android system-images
  --keep-simulator NAME
                       搭配 --simulators，保留這一台，可重複指定。NAME 是 iOS 模擬器的名稱或 UDID，
                       或 AVD 名稱，要完全相符；任何一個找不到，模擬器這一類就整個不清
  --projects [DIR]     在 DIR 底下找久未動過的 build/、.dart_tool 與 node_modules
                       可重複指定，或用冒號分隔多個目錄；不帶 DIR 時用環境變數 CLEAN_PROJECT_DIRS
                       拒絕 ~、/、~ 的上層目錄與 ~/Library 底下；隱藏目錄一律不進去
  --preset NAME        固定的組合，可以再疊加上面的選項
                         light     basic
                         standard  basic＋caches
                         full      全部，包含刪掉所有模擬器；有設 CLEAN_PROJECT_DIRS 才掃專案

其他：
  --stale-days N       --projects 的門檻天數（預設 30，最小 1）；「超過 N 天」＝ mtime 早於
                       執行當下往前 N×24 小時
  -h, --help           顯示這段說明

環境變數：
  LOG_DIR                log 目錄（預設 ~/logs/clean-dev-mac）
  KEEP_LOGS_DAYS         log 保留天數（預設 30，最小 1）；只在 --apply 時刪舊 log
  CODE_SIGN_CLONE_BASE   Chrome／Edge code_sign_clone 的上層目錄
                         （預設 $(dirname $(getconf DARWIN_USER_TEMP_DIR))/X）
  CLAUDE_TMP_DIR         Claude Code 暫存目錄（預設 /private/tmp/claude-<UID>）
  CLAUDE_TMP_DAYS        已結束的 session 的 scratchpad 閒置超過幾天才清（預設 1，範圍 1–99999）；
                         還開著的 session 不論多久都不清
  CLEAN_PROJECT_DIRS     放專案的目錄，冒號分隔多個（沒有預設值）；只有加
                         --projects（不帶目錄）或 --preset full 才會掃，單獨設定不會多清東西
  DISABLE_TOOL_COMMANDS  設為 true 時不執行 simctl／brew／npm／dart pub cache gc 等外部清理指令
                         （--simulators 的 iOS 模擬器與 runtime 整項略過）
                         （pub cache 改用路徑清理），且找 Flutter SDK 時只認 FLUTTER_ROOT
                         （不看 PATH 與預設安裝位置）
  FLUTTER_ROOT           Flutter SDK 根目錄；--caches 會清它的 bin/cache。沒設時從 PATH 上的
                         flutter 或 ~/development/flutter 等預設位置找。不論哪種來源，
                         都要有 bin/flutter 與 bin/internal、且不是 / 或 ~ 才會清
  PUB_CACHE              pub cache 位置（預設 ~/.pub-cache）；要有 hosted 或
                         global_packages、且不是 / 、~ 或 ~ 的上層目錄才會清

用假的 HOME 做沙盒測試時，CODE_SIGN_CLONE_BASE 與 CLAUDE_TMP_DIR 不走 HOME，
一定要一起覆寫，並設 DISABLE_TOOL_COMMANDS=true，否則會動到真實機器。
FLUTTER_ROOT、PUB_CACHE、CLEAN_PROJECT_DIRS 也不走 HOME：沙盒測試時要 unset 或指到沙盒裡。
EOF
}

# is_positive_int <值>  1 以上、不帶前導 0 的十進位整數回 0
is_positive_int() {
    case "$1" in
        ''|*[!0-9]*|0*) return 1 ;;
    esac
    return 0
}

add_project_dirs() {
    if [ -z "$PROJECT_DIRS" ]; then
        PROJECT_DIRS="$1"
    else
        PROJECT_DIRS="${PROJECT_DIRS}:$1"
    fi
}

# renamed_flag <舊旗標> <新旗標> <一起清 basic 的寫法>  舊旗標會順便清 basic，新旗標不會，所以不默默當成同義
renamed_flag() {
    echo "$1 已改成 $2，而且只清這一類；要和以前一樣連 basic 一起清，用 $3" >&2
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --large-dev)      LARGE_DEV=true ;;
        --output)
            case "${2:-}" in ''|-*) echo "--output 需要一個檔案路徑" >&2; usage; exit 2 ;; esac
            OUTPUT_FILE="$2"; shift ;;
        --apply)          DRY_RUN=false ;;
        --basic)          DO_BASIC=true ;;
        --caches)         DO_CACHES=true ;;
        --simulators)     DO_SIMULATORS=true ;;
        --keep-simulator)
            case "${2:-}" in ''|-*) echo "--keep-simulator 需要一個模擬器名稱" >&2; usage; exit 2 ;; esac
            KEEP_SIMULATORS="${KEEP_SIMULATORS}$2
"; shift ;;
        --projects)
            DO_PROJECTS=true
            # 沒有下一個參數、或下一個是旗標，就是沒帶目錄，改用 CLEAN_PROJECT_DIRS
            if [ $# -ge 2 ]; then
                case "$2" in
                    -*) ;;
                    # 空值多半是變數沒設（--projects "$DIR"）；不報錯就會什麼都沒清卻顯示成功
                    *) [ -n "${2//:/}" ] || { echo "--projects 的目錄是空的" >&2; exit 2; }
                       PROJECTS_GIVEN=true; add_project_dirs "$2"; shift ;;
                esac
            fi ;;
        --preset)
            case "${2:-}" in
                light)    DO_BASIC=true ;;
                standard) DO_BASIC=true; DO_CACHES=true ;;
                full)     DO_BASIC=true; DO_CACHES=true; DO_SIMULATORS=true; PRESET_FULL=true ;;
                *) echo "--preset 只能是 light、standard 或 full: ${2:-}" >&2; exit 2 ;;
            esac
            shift ;;
        --include-caches)     renamed_flag "$1" --caches "--preset standard" ;;
        --include-simulators) renamed_flag "$1" --simulators "--basic --simulators" ;;
        --include-projects)   renamed_flag "$1" "--projects（不帶目錄）" "--basic --projects" ;;
        --stale-days)
            [ $# -ge 2 ] || { echo "--stale-days 需要一個數字參數" >&2; usage; exit 2; }
            is_positive_int "$2" || { echo "--stale-days 必須是正整數（最小 1）: $2" >&2; exit 2; }
            STALE_SET=true; STALE_DAYS="$2"; shift ;;
        -h|--help)        usage; exit 0 ;;
        *) echo "未知參數: $1" >&2; usage; exit 2 ;;
    esac
    shift
done

if [ "$LARGE_DEV" = true ]; then
    case "${DRY_RUN}${DO_BASIC}${DO_CACHES}${DO_SIMULATORS}${DO_PROJECTS}${STALE_SET}${KEEP_SIMULATORS}" in
        truefalsefalsefalsefalsefalse) ;;
        *) echo "--large-dev 只能單獨執行（可加 --output）" >&2; exit 2 ;;
    esac
elif [ -n "$OUTPUT_FILE" ]; then
    echo "--output 只能搭配 --large-dev" >&2; exit 2
fi
if [ -n "$KEEP_SIMULATORS" ] && [ "$DO_SIMULATORS" = false ]; then
    echo "--keep-simulator 只能搭配 --simulators 或 --preset full" >&2; exit 2
fi
if [ "$PROJECTS_GIVEN" = false ]; then
    if [ "$DO_PROJECTS" = true ]; then
        [ -n "${CLEAN_PROJECT_DIRS//:/}" ] || { echo "--projects 沒帶目錄時，需要先設定環境變數 CLEAN_PROJECT_DIRS" >&2; exit 2; }
    fi
    if [ "$DO_PROJECTS" = true ] || [ "$PRESET_FULL" = true ]; then
        PROJECT_DIRS="$CLEAN_PROJECT_DIRS"
    fi
fi
if [ "${DO_BASIC}${DO_CACHES}${DO_SIMULATORS}${DO_PROJECTS}" = falsefalsefalsefalse ]; then
    DO_BASIC=true
fi
is_positive_int "$KEEP_LOGS_DAYS" || { echo "KEEP_LOGS_DAYS 必須是正整數（最小 1）: ${KEEP_LOGS_DAYS}" >&2; exit 2; }
# 位數上限：天數太大時換算成分鐘會溢位成負數，剛動過的也會被當成閒置
if ! is_positive_int "$CLAUDE_TMP_DAYS" || [ "${#CLAUDE_TMP_DAYS}" -gt 5 ]; then
    echo "CLAUDE_TMP_DAYS 必須是 1 到 99999 的整數: ${CLAUDE_TMP_DAYS}" >&2; exit 2
fi

# ============================================================
# 路徑正規化與 HOME 防呆（在建立 log 之前：HOME 不對就什麼都不做）
# ============================================================

# norm_text <路徑>  純文字正規化：// 壓成 /、去掉 /./ 與結尾的 /. 和 /；不碰檔案系統
norm_text() {
    local p="$1" prev="" sl=/
    [ -n "$p" ] || return 0
    while [ "$p" != "$prev" ]; do
        prev="$p"
        p="${p//\/\//$sl}"
        p="${p//\/.\//$sl}"
        case "$p" in */.) p="${p%/.}" ;; esac
        case "$p" in ?*/) p="${p%/}" ;; esac
    done
    [ -n "$p" ] || p=/
    printf '%s\n' "$p"
}

# norm_phys <路徑>  目錄存在時印出解析 symlink 後的實體路徑；不存在就不印
norm_phys() {
    [ -n "$1" ] && [ -d "$1" ] || return 0
    (cd "$1" 2>/dev/null && pwd -P)
}

case "${HOME:-}" in
    ''|/) echo "HOME 是空的或是 /（'${HOME:-}'），拒絕執行" >&2; exit 2 ;;
esac
if [ ! -d "$HOME" ]; then
    echo "HOME 不是存在的目錄（'${HOME}'），拒絕執行" >&2; exit 2
fi
HOME_T=$(norm_text "$HOME")
HOME_P=$(norm_phys "$HOME")
if [ "$HOME_T" = / ] || [ -z "$HOME_P" ] || [ "$HOME_P" = / ]; then
    echo "HOME 正規化後是 / 或無法解析（'${HOME}'），拒絕執行" >&2; exit 2
fi

# is_home_or_above <路徑>  文字或實體正規化後是 /、HOME 本身、或 HOME 的上層目錄時回 0
is_home_or_above() {
    local form h
    for form in "$(norm_text "$1")" "$(norm_phys "$1")"; do
        [ -n "$form" ] || continue
        [ "$form" = / ] && return 0
        for h in "$HOME_T" "$HOME_P"; do
            [ "$form" = "$h" ] && return 0
            case "${h}/" in "${form}/"*) return 0 ;; esac
        done
    done
    return 1
}

mkdir -p "${LOG_DIR}"
LOG_FILE="${LOG_DIR}/clean-dev-mac-$(date +%Y%m%d-%H%M%S).log"

# ============================================================
# 輸出
# ============================================================
# 顏色只在互動式終端啟用，log 檔裡不會混入 ANSI escape code
if [ -t 1 ]; then
    RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; DIM='\033[2m'; NC='\033[0m'
else
    RED=''; GREEN=''; YELLOW=''; DIM=''; NC=''
fi

HAD_ERROR=false

log() {
    local level="$1" color="$2" message="$3"
    local stamp
    stamp="[$(date '+%Y-%m-%d %H:%M:%S')]"
    printf '%b\n' "${stamp} ${color}[${level}]${NC} ${message}"
    printf '%s\n'  "${stamp} [${level}] ${message}" >> "${LOG_FILE}"
}

log_info() { log INFO "${GREEN}"  "$1"; }
log_warn() { log WARN "${YELLOW}" "$1"; }
log_skip() { log SKIP "${DIM}"    "$1"; }
log_error() { log ERROR "${RED}"  "$1"; HAD_ERROR=true; }
log_blank() { printf '\n'; printf '\n' >> "${LOG_FILE}"; }

# ============================================================
# 工具函式
# ============================================================

# 目錄大小（KB）。一定只印一個整數：du 遇到讀不到的子目錄會非 0 結束，但仍會印出部分大小，
#   舊寫法的 `|| echo 0` 會因此多印一行，讓呼叫端的算術運算出錯、整個函式中斷。
dir_kb() {
    [ -e "$1" ] || { echo 0; return; }
    { du -sk "$1" 2>/dev/null || true; } | awk 'NR == 1 {s = $1} END {print s + 0}'
}

# KB -> 人類可讀
human() {
    awk -v kb="${1:-0}" 'BEGIN {
        if (kb >= 1048576)   printf "%.2f GB", kb/1048576;
        else if (kb >= 1024) printf "%.1f MB", kb/1024;
        else                 printf "%d KB", kb;
    }'
}

free_space() {
    df -h / 2>/dev/null | awk 'NR==2 {print $4 " 可用（共 " $2 "）"}'
}

TOTAL_FREED_KB=0

# 防呆：拒絕刪除空字串、根目錄、HOME 本身與 HOME 的上層目錄。
#   先正規化再比對（//、/.、結尾 /），目錄存在時也比對 symlink 解析後的實體路徑。
unsafe_path() {
    [ -n "$1" ] || return 0
    is_home_or_above "$1"
}

# symlink_parent <路徑> [起點]  印出起點與路徑之間第一個是 symlink 的那一層；沒有就不印。
#   起點預設是 HOME（文字與實體兩種寫法都認）；明確設定或驗證過的根目錄（FLUTTER_ROOT、PUB_CACHE、
#   --projects）由呼叫端傳入，從那裡開始查。起點本身與它的上層不檢查：HOME 可以是 symlink
#   （/Users/x → /System/Volumes/Data/Users/x），/tmp、/var 也是。路徑不在起點底下（例如 /private/tmp
#   的 Claude 暫存）就不檢查。路徑本身是不是 symlink 由 clean／clean_older 的 -L 檢查負責。
symlink_parent() {
    local path base rel="" cur
    path=$(norm_text "$1")
    if [ -n "${2:-}" ]; then set -- "$(norm_text "$2")"; else set -- "$HOME_T" "$HOME_P"; fi
    for base in "$@"; do
        case "$path" in "${base}/"*) rel="${path#"${base}"/}"; break ;; esac
    done
    [ -n "$rel" ] || return 0
    cur="$base"
    while :; do
        case "$rel" in */*) ;; *) return 0 ;; esac
        cur="${cur}/${rel%%/*}"
        rel="${rel#*/}"
        if [ -L "$cur" ]; then
            printf '%s\n' "$cur"
            return 0
        fi
    done
}

# days_to_min <天數>  find -mmin 用的分鐘數。不用 -mtime：實測 BSD find 的 -mtime +N
#   要超過 N+1 天才命中（-mtime +1 要超過 48 小時才命中），與字面差一天。
#   -mmin +M 則是「超過 M 分鐘」，所以「超過 N 天」＝ -mmin +(N×1440)。
days_to_min() {
    echo $(( $1 * 1440 ))
}

# clean <purge|empty> <path> <描述> [起點] [大小KB]
#   purge — 連目錄本身一起刪
#   empty — 保留目錄本身，只清內容
#   起點：中間層 symlink 檢查的起點（見 symlink_parent），預設 HOME
#   大小：呼叫端已經量過就傳入，這裡不再量（大目錄要量十幾秒，會拉開「確認沒人用」與刪除的間隔）。
#     傳 shared 表示內容是 APFS clone：du 把共用的空間每份都算一次（實測 173 份報 254 GB，獨占 0），
#     所以不量、不印大小，也不計入總計
clean() {
    local mode="$1" path="$2" desc="$3" base="${4:-}" kb="${5:-}"

    if unsafe_path "$path"; then
        log_error "拒絕清除危險路徑：${desc} — '${path}'"
        return 0
    fi

    if [ -L "$path" ]; then
        log_skip "是 symlink，為安全起見略過：${desc} — ${path}"
        return 0
    fi

    if [ ! -e "$path" ]; then
        log_skip "不存在，略過：${desc}"
        return 0
    fi

    local link; link=$(symlink_parent "$path" "$base")
    if [ -n "$link" ]; then
        log_skip "路徑中間有 symlink（${link}），為安全起見略過：${desc} — ${path}"
        return 0
    fi

    local size freed
    if [ "$kb" = shared ]; then
        kb=0
        size="與 app 本體共用空間，實際釋放通常很少，不計入總量"
        freed="$size"
    else
        [ -n "$kb" ] || kb=$(dir_kb "$path")
        size=$(human "$kb")
        freed="釋放 ${size}"
    fi

    if [ "$DRY_RUN" = true ]; then
        log_info "[DRY-RUN] 會清除 ${desc} — ${size} — ${path}"
        TOTAL_FREED_KB=$((TOTAL_FREED_KB + kb))
        return 0
    fi

    local ok=true
    if [ "$mode" = "empty" ]; then
        find "$path" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || ok=false
    else
        rm -rf "$path" 2>/dev/null || ok=false
        [ -e "$path" ] && ok=false   # read-back：確認真的不見了
    fi

    if [ "$ok" = true ]; then
        log_info "✓ 已清除 ${desc} — ${freed} — ${path}"
        TOTAL_FREED_KB=$((TOTAL_FREED_KB + kb))
    else
        log_error "✗ 清除失敗（權限或檔案被佔用）：${desc} — ${path}"
    fi
}

# clean_older <path> <天數> <描述> [起點]  只刪第一層中超過 N 天沒動過的項目；起點同 clean
clean_older() {
    local path="$1" days="$2" desc="$3" base="${4:-}"

    if unsafe_path "$path"; then
        log_error "拒絕清除危險路徑：${desc} — '${path}'"
        return 0
    fi

    if [ -L "$path" ]; then
        log_skip "是 symlink，為安全起見略過：${desc} — ${path}"
        return 0
    fi

    if [ ! -d "$path" ]; then
        log_skip "不存在，略過：${desc}"
        return 0
    fi

    local link; link=$(symlink_parent "$path" "$base")
    if [ -n "$link" ]; then
        log_skip "路徑中間有 symlink（${link}），為安全起見略過：${desc} — ${path}"
        return 0
    fi

    local before; before=$(dir_kb "$path")
    local mins; mins=$(days_to_min "$days")

    if [ "$DRY_RUN" = true ]; then
        local n kb
        n=$(find "$path" -mindepth 1 -maxdepth 1 -mmin "+${mins}" 2>/dev/null | wc -l | tr -d ' ')
        kb=$(find "$path" -mindepth 1 -maxdepth 1 -mmin "+${mins}" -exec du -sk {} + 2>/dev/null | awk '{s+=$1} END {print s+0}')
        log_info "[DRY-RUN] 會清除 ${desc} 中 ${n} 個超過 ${days} 天的項目 — $(human "$kb") — ${path}"
        TOTAL_FREED_KB=$((TOTAL_FREED_KB + kb))
        return 0
    fi

    # 失敗判斷兩道：find 的 exit code（任何一次 rm 失敗都會讓它非 0），以及刪完再找一次
    # 符合條件卻還在的項目（只刪掉一部分的目錄 mtime 會被更新，所以不能只靠第二道）。
    local ok=true left
    find "$path" -mindepth 1 -maxdepth 1 -mmin "+${mins}" -exec rm -rf {} + 2>>"${LOG_FILE}" || ok=false
    left=$(find "$path" -mindepth 1 -maxdepth 1 -mmin "+${mins}" 2>/dev/null | wc -l | tr -d ' ')
    [ "$left" = 0 ] || ok=false

    local after; after=$(dir_kb "$path")
    local freed=$((before - after))
    [ "$freed" -lt 0 ] && freed=0
    TOTAL_FREED_KB=$((TOTAL_FREED_KB + freed))
    if [ "$ok" = true ]; then
        log_info "✓ 已清除 ${desc}（保留 ${days} 天內）— 釋放 $(human "$freed")"
    else
        log_error "✗ 清除失敗（權限或檔案被佔用）：${desc} — ${path}（仍有 ${left} 個超過 ${days} 天的項目；已釋放 $(human "$freed")，錯誤見 ${LOG_FILE}）"
    fi
}

# ============================================================
# 擁有者 app 判斷：在跑就逐項跳過，不等待
# ============================================================

# owner_running <key>  在跑回 0
owner_running() {
    case "$1" in
        xcode)          pgrep -x Xcode >/dev/null 2>&1 ;;
        simulator)      pgrep -x Simulator >/dev/null 2>&1 ;;
        booted_sim)     pgrep -x launchd_sim >/dev/null 2>&1 ;;
        xcodebuild)     pgrep -x xcodebuild >/dev/null 2>&1 ;;
        chrome)         pgrep -x "Google Chrome" >/dev/null 2>&1 ;;
        edge)           pgrep -x "Microsoft Edge" >/dev/null 2>&1 ;;
        cursor)         pgrep -x Cursor >/dev/null 2>&1 ;;
        # 開頭到路徑之間不能有 =：npm 起的 process（例如 MCP server）會把環境變數露在命令列裡，
        #   PATH 含 Android Studio 的 jbr 時，不加這個條件會被當成 Android Studio 在跑。
        #   更新程式另外列：它從快取目錄的 tmp 執行，路徑排在 -D…= 參數後面，而 tmp 正是這裡會清的
        android_studio) pgrep -f '^[^=]*Android Studio[^/]*\.app|com\.intellij\.updater\.Runner .*Android Studio[^/]*\.app' >/dev/null 2>&1 ;;
        gradle_daemon)  pgrep -f GradleDaemon >/dev/null 2>&1 ;;
        kotlin_daemon)  pgrep -f KotlinCompileDaemon >/dev/null 2>&1 ;;
        intellij)       pgrep -f 'IntelliJ IDEA[^/]*\.app' >/dev/null 2>&1 ;;
        emulator)       pgrep -f qemu-system >/dev/null 2>&1 ;;
        flutter_tool)   pgrep -f flutter_tools >/dev/null 2>&1 ;;
        dart_analyzer)  pgrep -f 'dart.*(analysis_server|language-server)' >/dev/null 2>&1 ;;
        kotlin_lsp)     pgrep -f 'kotlin-server|intellij-server' >/dev/null 2>&1 ;;
        *) return 1 ;;
    esac
}

owner_label() {
    case "$1" in
        xcode)          echo "Xcode" ;;
        simulator)      echo "Simulator" ;;
        booted_sim)     echo "開機中的模擬器（launchd_sim）" ;;
        xcodebuild)     echo "xcodebuild" ;;
        chrome)         echo "Google Chrome" ;;
        edge)           echo "Microsoft Edge" ;;
        cursor)         echo "Cursor" ;;
        android_studio) echo "Android Studio" ;;
        gradle_daemon)  echo "Gradle daemon" ;;
        kotlin_daemon)  echo "Kotlin compile daemon" ;;
        intellij)       echo "IntelliJ IDEA" ;;
        emulator)       echo "Android emulator（qemu-system）" ;;
        flutter_tool)   echo "flutter 指令（flutter_tools）" ;;
        dart_analyzer)  echo "Dart analysis server" ;;
        kotlin_lsp)     echo "Kotlin LSP" ;;
        *)              echo "$1" ;;
    esac
}

# busy_owner <key...>  印出第一個在跑的擁有者名稱；都沒在跑就回 1
busy_owner() {
    local key
    for key in "$@"; do
        if owner_running "$key"; then
            owner_label "$key"
            return 0
        fi
    done
    return 1
}

# skip_if_busy <path> <描述> <owner...>  有擁有者在跑就記錄並回 0（呼叫端應跳過）
skip_if_busy() {
    local path="$1" desc="$2"
    shift 2
    local who
    if who=$(busy_owner "$@"); then
        local size=""
        [ -n "$path" ] && [ -e "$path" ] && size=" — $(human "$(dir_kb "$path")")"
        if [ "$DRY_RUN" = true ]; then
            log_skip "[DRY-RUN] 會跳過 ${desc}：${who} 正在執行${size}"
        else
            log_skip "跳過 ${desc}：${who} 正在執行${size}"
        fi
        return 0
    fi
    return 1
}

have() { command -v "$1" >/dev/null 2>&1; }

tools_disabled() {
    if [ "$DISABLE_TOOL_COMMANDS" = true ]; then
        log_skip "略過（DISABLE_TOOL_COMMANDS）：不執行 $1"
        return 0
    fi
    return 1
}

# run_tool <描述> <量測路徑> <指令...>
#   用官方指令清理。dry-run 只量目錄、列出會執行的指令；apply 時比對前後大小。
run_tool() {
    local desc="$1" measure="$2"
    shift 2
    local cmd_text="$*"

    if tools_disabled "$cmd_text"; then
        return 0
    fi

    local before=0
    [ -n "$measure" ] && before=$(dir_kb "$measure")

    if [ "$DRY_RUN" = true ]; then
        log_info "[DRY-RUN] 會執行 \`${cmd_text}\` 清除 ${desc} — 目前 $(human "$before") — ${measure:-（無量測路徑）}"
        TOTAL_FREED_KB=$((TOTAL_FREED_KB + before))
        return 0
    fi

    if "$@" >> "${LOG_FILE}" 2>&1; then
        local after=0 freed
        [ -n "$measure" ] && after=$(dir_kb "$measure")
        freed=$((before - after))
        [ "$freed" -lt 0 ] && freed=0
        TOTAL_FREED_KB=$((TOTAL_FREED_KB + freed))
        log_info "✓ 已執行 \`${cmd_text}\`（${desc}）— 釋放 $(human "$freed")"
    else
        log_error "✗ 指令失敗：\`${cmd_text}\`（${desc}），輸出見 ${LOG_FILE}"
    fi
}

# ============================================================
# basic：--basic，沒指定類別時的預設
# ============================================================

tier_a_code_sign_clone() {
    if [ -z "$CODE_SIGN_CLONE_BASE" ]; then
        log_skip "取不到 DARWIN_USER_TEMP_DIR，略過 code_sign_clone"
        return 0
    fi
    local chrome="${CODE_SIGN_CLONE_BASE}/com.google.Chrome.code_sign_clone"
    local edge="${CODE_SIGN_CLONE_BASE}/com.microsoft.edgemac.code_sign_clone"

    # skip_if_busy 的路徑傳空字串：不印大小，理由同 clean 的 shared
    skip_if_busy "" "Chrome code_sign_clone" chrome \
        || clean empty "$chrome" "Chrome code_sign_clone（更新留下的簽章副本）" "" shared
    skip_if_busy "" "Edge code_sign_clone" edge \
        || clean empty "$edge" "Edge code_sign_clone（更新留下的簽章副本）" "" shared
}

tier_a_xcode() {
    # 建置產物另把 xcodebuild 列為擁有者：Xcode.app 沒開時，終端機的 flutter build ipa、xcodebuild archive 仍在用
    local dd="${HOME}/Library/Developer/Xcode/DerivedData"
    skip_if_busy "$dd" "Xcode DerivedData" xcode xcodebuild \
        || clean empty "$dd" "Xcode DerivedData"

    local products="${HOME}/Library/Developer/Xcode/Products"
    skip_if_busy "$products" "Xcode Products" xcode xcodebuild \
        || clean purge "$products" "Xcode Products"

    local xcache="${HOME}/Library/Caches/com.apple.dt.Xcode"
    skip_if_busy "$xcache" "Xcode 應用程式快取" xcode xcodebuild \
        || clean purge "$xcache" "Xcode 應用程式快取"

    if have xcrun; then
        if [ -n "$KEEP_SIMULATORS" ]; then
            # 要保留的可能正是失效的那一台；沒有要保留的由 simulators 逐台刪
            log_skip "有 --keep-simulator，略過 simctl delete unavailable"
        elif ! skip_if_busy "" "simctl delete unavailable" xcode simulator; then
            if [ "$DRY_RUN" = true ]; then
                log_info "[DRY-RUN] 會執行 \`xcrun simctl delete unavailable\`（刪除已無對應 runtime 的模擬器）"
            elif ! tools_disabled "xcrun simctl delete unavailable"; then
                if xcrun simctl delete unavailable >> "${LOG_FILE}" 2>&1; then
                    log_info "✓ 已執行 \`xcrun simctl delete unavailable\`"
                else
                    log_error "✗ 指令失敗：\`xcrun simctl delete unavailable\`"
                fi
            fi
        fi
    else
        log_skip "沒有 xcrun，略過 simctl delete unavailable"
    fi

    local simlogs="${HOME}/Library/Logs/CoreSimulator"
    skip_if_busy "$simlogs" "CoreSimulator logs" xcode simulator \
        || clean empty "$simlogs" "CoreSimulator logs"

    # CoreSimulator 快取與 XCTestDevices 另把 booted_sim、xcodebuild 列為擁有者：命令列的 xcodebuild test、
    #   simctl boot 開的 headless 模擬器不會有 Xcode／Simulator process，但仍在用這兩個目錄
    # 以下三項來自 Mole（tw93/mole lib/clean/dev.sh 的 clean_dev_mobile／clean_xcode_xctest_devices），
    # 都是 Xcode／CoreSimulator 會自己重建的東西
    local simcache="${HOME}/Library/Developer/CoreSimulator/Caches"
    skip_if_busy "$simcache" "CoreSimulator 快取" xcode simulator booted_sim xcodebuild \
        || clean empty "$simcache" "CoreSimulator 快取（dyld shared cache 等，會重建）"

    local xctest="${HOME}/Library/Developer/XCTestDevices"
    skip_if_busy "$xctest" "XCTestDevices" xcode simulator booted_sim xcodebuild \
        || clean empty "$xctest" "XCTestDevices（平行測試複製出來的模擬器）"

    local ib="${HOME}/Library/Developer/Xcode/UserData/IB Support"
    skip_if_busy "$ib" "Interface Builder 快取" xcode \
        || clean purge "$ib" "Interface Builder 快取"
}

# 開發工具的 log（來自 Mole：JetBrains 的 clean_dev_jetbrains_logs、clean_dev_cloud 的 gcloud／Azure logs）。
#   只是 log，刪了不影響任何設定；IDE 開著時被刪的 log 檔它會重開新檔
tier_a_dev_logs() {
    clean empty "${HOME}/Library/Logs/JetBrains" "JetBrains IDE logs"
    clean empty "${HOME}/.config/gcloud/logs"    "Google Cloud CLI logs"
    clean empty "${HOME}/.azure/logs"            "Azure CLI logs"
}

# codex_core <目錄名>  去掉平台後綴（-aarch64-apple-darwin、-x86_64-apple-darwin 等 -<arch>-apple-darwin）
codex_core() {
    printf '%s\n' "$1" | sed -E 's/-[A-Za-z0-9_]+-apple-darwin$//'
}

# codex_kind <目錄名>  印出 stable、pre 或 unknown
#   名稱＝版本＋可有可無的 -<arch>-apple-darwin 平台後綴。去掉後綴後，剩下的字串整串比對（不是只看開頭）：
#     ^[0-9]+(\.[0-9]+)*$                                      → stable（0.10.0）
#     ^[0-9]+(\.[0-9]+)*-(alpha|beta|rc|pre|dev)(\.?[0-9]+)*$  → pre（0.10.0-alpha.1、0.3.0-rc1、0.3.0-beta）
#     其他（0.3.0-linux、0.3.0-devbuild、0.3.0-alpha.1-linux 等） → unknown，一律保留，不參與「最新」的判斷
codex_kind() {
    local core; core=$(codex_core "$1")
    if grep -Eq '^[0-9]+(\.[0-9]+)*$' <<< "$core"; then
        echo stable
    elif grep -Eq '^[0-9]+(\.[0-9]+)*-(alpha|beta|rc|pre|dev)(\.?[0-9]+)*$' <<< "$core"; then
        echo pre
    else
        echo unknown
    fi
}

# codex_newest <releases 目錄>  印出要當成「最新」保留的版本目錄名；沒有可辨識的版本就不印
#   有穩定版時取最新的穩定版；完全沒有穩定版才取最新的預發行版。依去掉平台後綴後的版本排序（sort -V），
#   不同架構的名稱也能互相比較。不把穩定版和預發行版混在一起 sort -V：它會把 0.10.0-alpha.1 排在
#   0.10.0 後面，結果穩定版被刪、alpha 被當成最新保留。
codex_newest() {
    local stable="" pre="" name
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        case "$(codex_kind "$name")" in
            stable) stable="${stable}$(codex_core "$name")	${name}
" ;;
            pre)    pre="${pre}$(codex_core "$name")	${name}
" ;;
        esac
    done <<EOF
$(find "$1" -mindepth 1 -maxdepth 1 -type d -exec basename {} \;)
EOF
    local pool="$stable"
    [ -n "$pool" ] || pool="$pre"
    [ -n "$pool" ] || return 0
    printf '%s' "$pool" | sort -V | tail -n 1 | cut -f 2
}

tier_a_codex_releases() {
    local base="${HOME}/.codex/packages/standalone"
    local releases="${base}/releases"

    if [ ! -d "$releases" ]; then
        log_skip "不存在，略過：Codex CLI 舊版本"
        return 0
    fi

    local target current
    target=$(readlink "${base}/current" 2>/dev/null)
    current=$(basename "${target:-}")
    if [ -z "$target" ] || [ ! -d "${releases}/${current}" ]; then
        log_skip "解析不到 Codex current 指向的版本，整項略過（不刪任何版本）"
        return 0
    fi

    local newest
    newest=$(codex_newest "$releases")
    log_info "Codex CLI：保留 current=${current}、最新=${newest:-（沒有可辨識的版本）}"

    # 用 heredoc 而不是 pipe：pipe 會讓 while 跑在 subshell，TOTAL_FREED_KB 會遺失
    local name
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        [ "$name" = "$current" ] && continue
        [ "$name" = "$newest" ] && continue
        if [ "$(codex_kind "$name")" = unknown ]; then
            log_info "Codex CLI：無法辨識版本名稱，保留 ${name}"
            continue
        fi
        clean purge "${releases}/${name}" "Codex CLI 舊版本 ${name}"
    done <<EOF
$(find "$releases" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort -V)
EOF
}

# 還開著的 Claude Code session。結果放全域變數（呼叫端要同時拿到清單與原因）：
#   CLAUDE_OPEN     前後都有空白的清單，含 session id 與 scratchpad 編號（s/<編號>）
#   CLAUDE_UNKNOWN  非空＝有 session 對不到 scratchpad，內容是原因；此時 s/ 底下一律不能刪
#   CLAUDE_BLIND    非空＝有登記檔讀不到或讀不懂，連開著哪些 session id 都不確定；此時什麼都不能刪
# scratchpad 的目錄名是編號，不是 session id；對照只寫在該 session 的對話紀錄（scratchpadDirectory）。
# claude -p（entrypoint 是 sdk-cli）沒有自己的 scratchpad，對不到是正常的。
CLAUDE_PAD_RE='"scratchpadDirectory":"[^"]*/s/[0-9]*/scratchpad"'
claude_open_sessions() {
    local cfg="${CLAUDE_CONFIG_DIR:-${HOME}/.claude}" f json pid sid pads
    CLAUDE_OPEN=" "
    CLAUDE_UNKNOWN=""
    CLAUDE_BLIND=""
    if [ ! -d "${cfg}/sessions" ]; then
        CLAUDE_UNKNOWN="找不到 ${cfg}/sessions"
        return 0
    fi
    if [ ! -r "${cfg}/sessions" ] || [ ! -x "${cfg}/sessions" ]; then
        CLAUDE_BLIND="讀不到 ${cfg}/sessions"
        CLAUDE_UNKNOWN="$CLAUDE_BLIND"
        return 0
    fi
    for f in "${cfg}"/sessions/*.json; do
        [ -f "$f" ] || continue
        json=$(tr '\n' ' ' 2>/dev/null < "$f")
        pid=$(printf '%s\n' "$json" | sed -n 's/.*"pid"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p')
        sid=$(printf '%s\n' "$json" | sed -n 's/.*"sessionId"[[:space:]]*:[[:space:]]*"\([0-9A-Za-z-][0-9A-Za-z-]*\)".*/\1/p')
        if [ -z "$pid" ] || [ -z "$sid" ]; then
            [ -e "$f" ] || continue   # 讀取途中 session 剛好結束，登記檔已移除
            CLAUDE_BLIND="讀不懂 ${f}"
            CLAUDE_UNKNOWN="$CLAUDE_BLIND"
            continue
        fi
        kill -0 "$pid" 2>/dev/null || continue
        CLAUDE_OPEN="${CLAUDE_OPEN}${sid} "
        pads=$(cat "${cfg}"/projects/*/"${sid}.jsonl" 2>/dev/null \
            | grep -o "$CLAUDE_PAD_RE" \
            | sed 's|.*/s/\([0-9]*\)/scratchpad"$|\1|' | sort -u | tr '\n' ' ')
        if [ -n "$pads" ]; then
            CLAUDE_OPEN="${CLAUDE_OPEN}${pads}"
        elif ! grep -q '"entrypoint"[[:space:]]*:[[:space:]]*"sdk-cli"' <<< "$json"; then
            CLAUDE_UNKNOWN="session ${sid}（pid ${pid}）還開著，但查不到它的 scratchpad"
        fi
    done
}

# 對話紀錄裡查得到所屬 session 的 scratchpad 編號，放進 CLAUDE_OWNED。查不到的不能當成「已結束」：
#   用另一個 CLAUDE_CONFIG_DIR 開的 session 共用同一個暫存目錄，但登記檔與對話紀錄都在別處。
claude_owned_pads() {
    CLAUDE_OWNED=" $(find "${CLAUDE_CONFIG_DIR:-${HOME}/.claude}/projects/" -mindepth 2 -maxdepth 2 -name '*.jsonl' \
        -exec grep -h -m1 -o "$CLAUDE_PAD_RE" {} + 2>/dev/null \
        | sed 's|.*/s/\([0-9]*\)/scratchpad"$|\1|' | sort -u | tr '\n' ' ')"
}

# claude_used_files  重查程式正在用的檔案，放進 CLAUDE_USED；lsof 沒有輸出時回 1
claude_used_files() {
    local all
    # lsof 有讀不到的項目時會回非 0 但仍印出其餘結果，所以看有沒有輸出，不看 exit code
    all=$(/usr/sbin/lsof -nP -Fn -u "$(id -u)" 2>/dev/null)
    [ -n "$all" ] || return 1
    CLAUDE_USED=$(grep -F "$(basename "$CLAUDE_TMP_DIR")/" <<< "$all")
    return 0
}

# claude_keep <實體路徑> <名稱> <分鐘數> <是不是 scratchpad>  要保留時把原因放進 KEEP，可以刪就是空的
claude_keep() {
    KEEP=""
    case "$CLAUDE_OPEN" in *" $2 "*) KEEP=open; return 0 ;; esac
    if [ "$4" = true ]; then
        case "$CLAUDE_OWNED" in *" $2 "*) ;; *) KEEP=unowned; return 0 ;; esac
    fi
    if [ -n "$(find "$1" -mmin "-$3" -print -quit 2>/dev/null)" ]; then KEEP=recent; return 0; fi
    case "${CLAUDE_USED}"$'\n' in
        *"n$1/"*|*"n$1"$'\n'*) KEEP=used ;;
    esac
    return 0
}

# claude_blocked <是不是 scratchpad>  整項不能刪時印出原因
claude_blocked() {
    if [ "$1" = true ]; then printf '%s' "$CLAUDE_UNKNOWN"; else printf '%s' "$CLAUDE_BLIND"; fi
}

# claude_restore <改名後的路徑> <原路徑>  把沒刪掉的改回原名；原名已經又被建立時留在原地並提醒
claude_restore() {
    [ -e "$1" ] || return 0
    if [ -e "$2" ] || [ -L "$2" ] || ! mv "$1" "$2" 2>/dev/null; then
        log_warn "無法改回原名，內容留在 ${1}（原路徑 ${2}）"
    fi
}

# clean_claude_sessions <目錄> <天數> <描述>  刪第一層的項目；保留哪些見 claude_keep。
#   刪數十 GB 要好幾分鐘，期間使用者可能 resume 舊 session，所以每一份都先改名、重查、再刪：
#   登記檔一定最後才讀：量大小、lsof、掃整棵樹都要好幾秒，排在它後面的話，那幾秒內 resume 的會被刪。
#   讀登記檔時已開著的就改回原名；之後緊接著 rm，那時才登記的救不回來。
clean_claude_sessions() {
    local dir days="$2" desc="$3" d name mins hold why kb ispad=false open=0 unowned=0 recent=0 used=0
    dir=$(cd "$1" 2>/dev/null && pwd -P) || return 0
    [ "$(basename "$dir")" = s ] && ispad=true
    mins=$(days_to_min "$days")
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        name=$(basename "$d"); name="${name#.cleaning-}"   # 上次刪到一半留下的，照原名判斷
        hold="${dir}/.cleaning-${name}"
        claude_keep "$d" "$name" "$mins" "$ispad"
        if [ -z "$KEEP" ] && [ "$DRY_RUN" != true ] && [ ! -L "$d" ]; then
            if [ "$ispad" = true ]; then
                # 先查一次，已經重新開啟的就不必動它；專案目錄可能有上百份，只在改名後查
                claude_open_sessions
                why=$(claude_blocked "$ispad")
                [ -z "$why" ] || { log_warn "無法確認哪些還在用，其餘不刪：${desc}（${why}）"; break; }
                claude_keep "$d" "$name" "$mins" "$ispad"
            fi
            if [ -z "$KEEP" ]; then
                if [ "$d" != "$hold" ]; then
                    if [ -e "$hold" ] || [ -L "$hold" ]; then
                        log_skip "上次中斷留下的 ${hold} 還在，這份下次再清：${desc}/${name}"
                        continue
                    fi
                    if ! mv "$d" "$hold" 2>/dev/null; then
                        log_error "✗ 無法改名，略過：${desc}/${name} — ${d}"
                        continue
                    fi
                fi
                kb=$(dir_kb "$hold")
                if ! claude_used_files; then
                    claude_restore "$hold" "${dir}/${name}"
                    log_warn "lsof 沒有輸出，其餘不刪：${desc}"; break
                fi
                claude_keep "$hold" "$name" "$mins" "$ispad"
                claude_open_sessions
                why=$(claude_blocked "$ispad")
                if [ -n "$why" ]; then
                    claude_restore "$hold" "${dir}/${name}"
                    log_warn "無法確認哪些還在用，其餘不刪：${desc}（${why}）"; break
                fi
                case "$CLAUDE_OPEN" in *" ${name} "*) KEEP=open ;; esac
                [ -n "$KEEP" ] || clean purge "$hold" "${desc}/${name}" "" "$kb"
                claude_restore "$hold" "${dir}/${name}"
            fi
        elif [ -z "$KEEP" ]; then
            clean purge "$d" "${desc}/${name}"
        elif [ "$d" = "$hold" ] && [ "$DRY_RUN" != true ]; then
            claude_restore "$d" "${dir}/${name}"
            [ -e "$d" ] || log_info "上次刪到一半中斷，這次要保留，已還原名稱，內容可能不完整：${desc}/${name}"
        fi
        case "$KEEP" in
            open) open=$((open + 1)) ;;
            unowned) unowned=$((unowned + 1)) ;;
            recent) recent=$((recent + 1)) ;;
            used) used=$((used + 1)) ;;
        esac
    done <<EOF
$(find "$dir" -mindepth 1 -maxdepth 1 2>/dev/null)
EOF
    # 專案目錄可能有上百個，保留的份數只在 s/ 印
    if [ "$ispad" = true ]; then
        log_info "${desc}：保留 $((open + unowned + recent + used)) 份（session 還開著 ${open}、${days} 天內動過 ${recent}、有程式在用 ${used}、查不到所屬 session ${unowned}）"
    fi
}

tier_a_claude_tmp() {
    # 兩種版面：s/<編號>/scratchpad（各 session 的工作副本，一天就能長到數十 GB）與
    # <專案>/<session id>（工具輸出，很小）。只刪第二層，不刪第一層目錄本身。
    # 刪的是第二層，clean 擋不到「第一層是 HOME」的情況，所以在這裡就擋掉 HOME 與它的上層
    if unsafe_path "$CLAUDE_TMP_DIR"; then
        log_error "拒絕清除危險路徑：Claude Code 暫存 — '${CLAUDE_TMP_DIR}'"
        return 0
    fi
    if [ ! -d "$CLAUDE_TMP_DIR" ]; then
        log_skip "不存在，略過：Claude Code 暫存（${CLAUDE_TMP_DIR}）"
        return 0
    fi
    local project name why days desc
    claude_open_sessions
    if ! claude_used_files; then
        log_warn "lsof 沒有輸出，無法確認有沒有程式在用，Claude Code 暫存整項略過"
        return 0
    fi
    claude_owned_pads
    while IFS= read -r project; do
        [ -n "$project" ] || continue
        name=$(basename "$project")
        if [ "$name" = s ]; then
            days="$CLAUDE_TMP_DAYS"; desc="Claude Code scratchpad"; why=$(claude_blocked true)
        else
            days=7; desc="Claude Code 暫存 ${name}"; why=$(claude_blocked false)
        fi
        if [ -n "$why" ]; then
            log_warn "無法確認哪些還在用，整項略過：${desc} — $(human "$(dir_kb "$project")") — ${project}（${why}）"
        else
            clean_claude_sessions "$project" "$days" "$desc"
        fi
    done <<EOF
$(find "$CLAUDE_TMP_DIR" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
EOF
}

tier_a_homebrew() {
    if ! have brew; then
        log_skip "沒有 brew，略過 Homebrew cleanup"
        return 0
    fi
    if tools_disabled "brew cleanup --prune=all"; then
        return 0
    fi
    if [ "$DRY_RUN" = true ]; then
        local summary
        summary=$(brew cleanup -n --prune=all 2>/dev/null | grep -i 'would free' | tail -n 1)
        log_info "[DRY-RUN] 會執行 \`brew cleanup --prune=all\` — ${summary:-沒有可清的項目}（未計入總量）"
        return 0
    fi
    local out
    if out=$(brew cleanup --prune=all 2>&1); then
        printf '%s\n' "$out" >> "${LOG_FILE}"
        log_info "✓ 已執行 \`brew cleanup --prune=all\` — $(printf '%s\n' "$out" | grep -i 'freed' | tail -n 1)"
    else
        printf '%s\n' "$out" >> "${LOG_FILE}"
        log_error "✗ 指令失敗：\`brew cleanup --prune=all\`"
    fi
}

tier_a_codex_runtimes() {
    local dir="${HOME}/.cache/codex-runtimes"
    if [ ! -d "$dir" ]; then
        log_skip "不存在，略過：codex-runtimes 安裝暫存"
        return 0
    fi
    local found=false p
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        found=true
        clean purge "$p" "Codex runtime 安裝暫存 $(basename "$p")"
    done <<EOF
$(find "$dir" -mindepth 1 -maxdepth 1 -name 'codex-runtime-install-*' -mmin "+$(days_to_min 1)" 2>/dev/null)
EOF
    [ "$found" = true ] || log_skip "沒有超過 1 天的 codex-runtime-install-* 暫存"
}

# 只報告：清了會掉資料或要改設定的大目錄，script 不刪，處理方式見 docs/disk-space-knowledge.md
tier_a_home_data_report() {
    local d
    # 有 --simulators 時由那一類處理 ~/.android/avd，這裡就不再報告
    if [ "$DO_SIMULATORS" != true ]; then
        for d in "${HOME}"/.android/avd/*.avd; do
            [ -d "$d" ] && [ ! -L "$d" ] || continue
            log_info "[只報告] Android 模擬器 $(basename "$d" .avd) — $(human "$(dir_kb "$d")")（要縮小用 Device Manager 的 Wipe Data，模擬器內資料會消失）"
        done
    fi
    d="${HOME}/.claude/projects"
    if [ -d "$d" ] && [ ! -L "$d" ]; then
        log_info "[只報告] Claude Code 對話紀錄 — $(human "$(dir_kb "$d")") — ${d}（保留天數由 ~/.claude/settings.json 的 cleanupPeriodDays 控制，預設 30）"
    fi
    d="${HOME}/.codex/sessions"
    if [ -d "$d" ] && [ ! -L "$d" ]; then
        log_info "[只報告] Codex 對話紀錄 — $(human "$(dir_kb "$d")") — ${d}（要清就手動刪舊的年／月目錄）"
    fi
}

run_tier_a() {
    log_info "=== basic：沒有副作用或只是重建成本 ==="
    tier_a_code_sign_clone
    tier_a_xcode
    tier_a_codex_releases
    tier_a_claude_tmp
    tier_a_homebrew
    tier_a_codex_runtimes
    tier_a_home_data_report
    tier_a_dev_logs
}

# ============================================================
# caches：--caches，會重新下載
# ============================================================

# npm_foreign_owned  印出 ~/.npm 底下第一個不屬於目前使用者的項目（找到一個就停，不掃完整棵樹）；沒有就不印。
#   以前用 sudo 跑過 npm（例如 sudo npm install -g）時，npm 會以 root 身分把檔案寫進 ~/.npm，
#   之後 npm cache clean 刪到它們就 EACCES。只讀不改，不是外部清理指令，DISABLE_TOOL_COMMANDS 時照樣檢查。
npm_foreign_owned() {
    [ -d "${HOME}/.npm" ] || return 0
    find "${HOME}/.npm" ! -user "$(id -u)" -print -quit 2>/dev/null
}

tier_b_packages() {
    if have npm; then
        # script 不呼叫 sudo：只提示使用者自己修，npm cache clean 照樣執行（其餘檔案仍清得掉）；
        # 描述帶上提示，npm 失敗時的 ERROR 也看得到原因
        local npm_foreign npm_desc="npm cache"
        npm_foreign=$(npm_foreign_owned)
        if [ -n "$npm_foreign" ]; then
            log_warn "npm 的目錄 ~/.npm 底下有不屬於你的檔案（例如 ${npm_foreign}），通常是以前用 sudo 執行過 npm 留下的；不修的話 npm cache clean 會在這些檔案上失敗（EACCES）。請自己執行：sudo chown -R $(id -u):$(id -g) ~/.npm"
            npm_desc="npm cache；有不屬於你的檔案，見上方 WARN 的 chown 提示"
        fi
        run_tool "$npm_desc" "${HOME}/.npm/_cacache" npm cache clean --force
    else
        log_skip "沒有 npm，略過 npm cache"
    fi

    # pnpm／go 的量測路徑要呼叫工具本身才拿得到，所以 DISABLE 判斷要放在取路徑之前
    if ! have pnpm; then
        log_skip "沒有 pnpm，略過 pnpm store"
    elif ! tools_disabled "pnpm store path、pnpm store prune"; then
        local store
        store=$(pnpm store path 2>/dev/null)
        run_tool "pnpm store（只刪沒被任何專案引用的套件）" "$store" pnpm store prune
    fi

    clean purge "${HOME}/.npm/_logs" "npm log"

    # Yarn／Bun 直接清路徑，不用 `yarn cache clean`：yarn 指令實際跑 v1 還是 Berry 取決於
    # corepack 與所在目錄，兩版清的位置不同；直接清路徑則兩版都涵蓋。
    # 每個路徑只清這一次，不再另跑官方指令。
    clean purge "${HOME}/Library/Caches/Yarn"  "Yarn v1 快取"
    clean purge "${HOME}/.yarn/berry/cache"    "Yarn Berry 快取"
    clean purge "${HOME}/.bun/install/cache"   "Bun 快取"

    if ! have go; then
        log_skip "沒有 go，略過 Go cache"
    elif ! tools_disabled "go env、go clean -cache、go clean -modcache"; then
        run_tool "Go build cache" "$(go env GOCACHE 2>/dev/null)" go clean -cache
        run_tool "Go module cache" "$(go env GOMODCACHE 2>/dev/null)" go clean -modcache
    fi

    if have dotnet; then
        run_tool "NuGet 快取" "${HOME}/.nuget/packages" dotnet nuget locals all --clear
    else
        log_skip "沒有 dotnet，略過 NuGet 快取"
    fi

    # Gradle：保留 wrapper（Gradle 本體）與 gradle.properties（常含 signing 設定），只清下面三個。
    #   IntelliJ 開著 Gradle 專案時，即使 daemon 已經結束，同步專案仍會讀 caches，所以也列為擁有者
    if ! skip_if_busy "${HOME}/.gradle" "Gradle caches／daemon／.tmp" android_studio intellij gradle_daemon kotlin_daemon emulator; then
        log_info "Gradle：保留 wrapper（Gradle 本體）與 gradle.properties（常含 signing 設定）"
        clean purge "${HOME}/.gradle/caches" "Gradle caches"
        clean purge "${HOME}/.gradle/daemon" "Gradle daemon log"
        clean purge "${HOME}/.gradle/.tmp"   "Gradle 暫存"
    fi

    clean purge "${HOME}/Library/Caches/CocoaPods" "CocoaPods 快取"

    local spm="${HOME}/Library/Caches/org.swift.swiftpm"
    skip_if_busy "$spm" "SwiftPM 快取" xcode xcodebuild \
        || clean purge "$spm" "SwiftPM 快取"

    clean purge "${HOME}/.dartServer" "Dart analysis server 快取"

    tier_b_pub_cache
    tier_b_flutter_sdk
}

# is_pub_cache <路徑>  長得像 pub cache 回 0
#   條件：不是 /、HOME 或 HOME 的上層目錄，且底下有 hosted 或 global_packages 其中之一。
#   不看目錄名稱：預設路徑一定叫 .pub-cache，而明確設定的 PUB_CACHE 可以是任何名字，
#   所以名稱擋不到任何東西。也不把 bin 當標記：bin 太常見（~/bin 就有），擋不住 PUB_CACHE=$HOME。
is_pub_cache() {
    [ -n "$1" ] && [ -d "$1" ] || return 1
    is_home_or_above "$1" && return 1
    [ -d "$1/hosted" ] || [ -d "$1/global_packages" ]
}

# pub cache：保留 bin 與 global_packages（pub global 裝的 melos、fvm 等）。
# 不用 dart 官方的 cache clean 子指令：它會連 global 工具一起清掉。
#
# 有 dart 且沒設 DISABLE_TOOL_COMMANDS 時用 `dart pub cache gc --force`：只刪沒被任何
#   active root（跑過 pub get 的專案與 global 工具）引用的套件，作用中專案的依賴不必重新下載。
#   這條路徑不清 hosted-hashes：gc 會自己刪掉被刪套件的 hash，而保留下來的套件少了 hash，
#   下次 pub get 會整包重新下載（pub -v 的訊息：has no content-hash - redownloading）。
# 否則退回路徑清理：hosted、git 整個清掉，hosted-hashes 隨 hosted 一起失效，也一起清。
# 兩條路徑都清 .tmp（舊版 pub 暫存）與 _temp（新版 pub 下載暫存）。
tier_b_pub_cache() {
    local pub="${PUB_CACHE:-${HOME}/.pub-cache}"
    if [ ! -d "$pub" ]; then
        log_skip "不存在，略過：pub cache（${pub}）"
        return 0
    fi
    if ! is_pub_cache "$pub"; then
        log_warn "不像 pub cache（是 /、~ 或其上層，或底下沒有 hosted／global_packages），不清：${pub}"
        return 0
    fi
    skip_if_busy "$pub" "pub cache" flutter_tool dart_analyzer && return 0

    if [ "$DISABLE_TOOL_COMMANDS" != true ] && have dart; then
        log_info "pub cache：用 dart pub cache gc 只清沒被引用的套件；保留 bin、global_packages 與 hosted-hashes"
        run_tool "pub cache 沒被任何專案引用的套件" "$pub" env PUB_CACHE="$pub" dart pub cache gc --force
    else
        if [ "$DISABLE_TOOL_COMMANDS" = true ]; then
            log_skip "DISABLE_TOOL_COMMANDS=true，不執行 dart pub cache gc，改用路徑清理"
        else
            log_skip "沒有 dart，不執行 dart pub cache gc，改用路徑清理"
        fi
        log_info "pub cache：保留 bin 與 global_packages（pub global 裝的工具）"
        clean purge "${pub}/hosted"        "pub cache hosted 套件" "$pub"
        clean purge "${pub}/hosted-hashes" "pub cache 套件 hash（隨 hosted 一起失效）" "$pub"
        clean purge "${pub}/git"           "pub cache git 套件" "$pub"
    fi
    clean purge "${pub}/.tmp"  "pub cache 暫存" "$pub"
    clean purge "${pub}/_temp" "pub cache 下載暫存" "$pub"
}

# is_flutter_sdk <路徑>  看起來是 Flutter SDK 根目錄回 0：要有 bin/flutter 與 bin/internal，
#   且不是 /、HOME 或 HOME 的上層目錄（例如 FLUTTER_ROOT=$HOME 時 ~/bin/cache 不是 SDK 的東西）
is_flutter_sdk() {
    [ -n "$1" ] && [ -d "$1" ] || return 1
    is_home_or_above "$1" && return 1
    [ -f "$1/bin/flutter" ] && [ -d "$1/bin/internal" ]
}

# detect_flutter_root  印出 Flutter SDK 根目錄候選；找不到就不印
#   有設 FLUTTER_ROOT 就只用它（驗證交給呼叫端，驗不過就不清，不改找別的）。
#   自動偵測的候選要通過 is_flutter_sdk 且有 bin/cache 才採用。
#   DISABLE_TOOL_COMMANDS=true 時只認明確設定的 FLUTTER_ROOT：假 HOME 沙盒若透過 PATH
#   或預設位置找，會找到真實機器上的 SDK 並把它的 bin/cache 刪掉。
detect_flutter_root() {
    if [ -n "${FLUTTER_ROOT:-}" ]; then
        echo "${FLUTTER_ROOT}"; return
    fi
    [ "$DISABLE_TOOL_COMMANDS" = true ] && return
    local bin; bin=$(command -v flutter 2>/dev/null || true)
    if [ -n "$bin" ]; then
        local resolved; resolved=$(readlink "$bin" 2>/dev/null || echo "$bin")
        case "$resolved" in
            /*) ;;
            *) resolved="$(dirname "$bin")/$resolved" ;;
        esac
        local root; root=$(cd "$(dirname "$resolved")/.." 2>/dev/null && pwd)
        is_flutter_sdk "$root" && [ -d "${root}/bin/cache" ] && { echo "$root"; return; }
    fi
    local c
    for c in "${HOME}/development/flutter" "${HOME}/flutter" "${HOME}/sdk/flutter" "/opt/flutter"; do
        is_flutter_sdk "$c" && [ -d "${c}/bin/cache" ] && { echo "$c"; return; }
    done
}

# Flutter SDK artifacts：下次執行 flutter 會自動 precache。
# 擁有者：flutter_tools（flutter run／build 在用 engine；Xcode 與 Gradle 建 Flutter 專案時也經由它）、
# Dart analysis server（IDE 開著時它就是從 bin/cache/dart-sdk 執行的）。
# 不把 Xcode／Android Studio 本身列為擁有者：它們開著不代表在用 Flutter，真正在用時會有上面兩個 process。
tier_b_flutter_sdk() {
    local root
    root=$(detect_flutter_root)
    if [ -z "$root" ]; then
        if [ "$DISABLE_TOOL_COMMANDS" = true ]; then
            log_skip "DISABLE_TOOL_COMMANDS=true 且未設 FLUTTER_ROOT，略過 Flutter SDK bin/cache"
        else
            log_skip "找不到 Flutter SDK，略過 bin/cache"
        fi
        return 0
    fi
    if ! is_flutter_sdk "$root"; then
        log_warn "FLUTTER_ROOT 不像 Flutter SDK（缺 bin/flutter 或 bin/internal，或是 /、~ 或其上層），不清：${root}"
        return 0
    fi
    local cache="${root}/bin/cache"
    if [ ! -e "$cache" ] && [ ! -L "$cache" ]; then
        log_skip "不存在，略過：Flutter SDK artifacts（${cache}）"
        return 0
    fi
    skip_if_busy "$cache" "Flutter SDK artifacts" flutter_tool dart_analyzer \
        || clean purge "$cache" "Flutter SDK artifacts（下次執行 flutter 會自動 precache）" "$root"
}

# Playwright 只報告：同一瀏覽器有多個 revision 時，舊 revision 可手動刪（見文件）
tier_b_playwright_report() {
    local d
    for d in "${HOME}"/Library/Caches/ms-playwright*; do
        [ -d "$d" ] || continue
        log_info "[只報告] $(basename "$d") — $(human "$(dir_kb "$d")") — ${d}"
    done
    local pw="${HOME}/Library/Caches/ms-playwright"
    [ -d "$pw" ] || return 0
    # 名稱格式為 <browser>-<revision>；每個 browser 只留最新 revision，其餘列為可手動清
    find "$pw" -mindepth 1 -maxdepth 1 -type d -name '*-[0-9]*' -exec basename {} \; \
        | awk -F- '{rev=$NF; name=substr($0, 1, length($0)-length(rev)-1); print name "\t" rev}' \
        | sort -k1,1 -k2,2n \
        | awk -F'\t' '{ if ($1 == prev) print prev_full; prev=$1; prev_full=$1 "-" $2 }' \
        | while IFS= read -r old; do
            log_info "[只報告] Playwright 舊 revision：${old} — $(human "$(dir_kb "${pw}/${old}")")（手動刪除方式見 docs/disk-space-knowledge.md）"
        done
}

tier_b_xcode_browsers() {
    local ds="${HOME}/Library/Developer/Xcode/iOS DeviceSupport"
    skip_if_busy "$ds" "iOS DeviceSupport" xcode \
        || clean_older "$ds" 90 "iOS DeviceSupport"
    ds="${HOME}/Library/Developer/Xcode/watchOS DeviceSupport"
    skip_if_busy "$ds" "watchOS DeviceSupport" xcode \
        || clean_older "$ds" 90 "watchOS DeviceSupport"

    local c
    c="${HOME}/Library/Caches/Google/Chrome"
    skip_if_busy "$c" "Chrome 快取" chrome || clean empty "$c" "Chrome 快取"
    c="${HOME}/Library/Caches/Microsoft Edge"
    skip_if_busy "$c" "Edge 快取" edge || clean empty "$c" "Edge 快取"
    c="${HOME}/Library/Caches/Cursor"
    skip_if_busy "$c" "Cursor 快取" cursor || clean empty "$c" "Cursor 快取"
}

# version_split <名稱>  名稱結尾是純數字版本（1.9.23、2026.1.1）時印出「前綴<TAB>版本」；否則不印
#   前綴裡還有 N.N 的不算（2.1.0-RC1、2.2.0-dev-1234 是預發行版，結尾的數字不是版本）。
version_split() {
    printf '%s\n' "$1" | sed -nE 's/^(.*[^0-9.])([0-9]+(\.[0-9]+)*)$/\1	\2/p' | grep -Ev '[0-9]\.[0-9].*	'
}

# keep_newest_versions <上層目錄> <find -name pattern> <描述>
#   第一層符合 pattern 的目錄依「版本號前面的前綴」分組，每組只保留版本最新的一個（sort -V），其餘 purge。
#   前綴不同就是不同組（kotlin-native-prebuilt-macos-aarch64- 與 -x86_64- 各留一個）；
#   名稱結尾不是純數字版本的（2.1.0-RC、2.1.0-RC1、dependencies 等）認不出來，一律保留。
keep_newest_versions() {
    local parent="$1" pattern="$2" desc="$3" tab='	'
    if [ ! -d "$parent" ]; then
        log_skip "不存在，略過：${desc}"
        return 0
    fi

    local list="" name split
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        split=$(version_split "$name")
        if [ -z "$split" ]; then
            log_info "${desc}：無法辨識版本，保留 ${name}"
            continue
        fi
        list="${list}${split}${tab}${name}
"
    done <<EOF
$(find "$parent" -mindepth 1 -maxdepth 1 -type d -name "$pattern" -exec basename {} \; | sort)
EOF
    if [ -z "$list" ]; then
        log_skip "沒有可辨識版本的項目，略過：${desc}"
        return 0
    fi

    # 每組的最新版：組內只排「版本<TAB>名稱」，不把不同前綴混在一起 sort -V
    local keep="" prefix
    while IFS= read -r prefix; do
        [ -n "$prefix" ] || continue
        keep="${keep}$(printf '%s' "$list" | awk -F'\t' -v p="$prefix" '$1 == p {print $2 "\t" $3}' | sort -V | tail -n 1 | cut -f 2)
"
    done <<EOF
$(printf '%s' "$list" | cut -f 1 | sort -u)
EOF

    while IFS="$tab" read -r prefix _ name; do
        [ -n "$name" ] || continue
        case "
${keep}" in
            *"
${name}
"*) log_info "${desc}：保留最新版 ${name}" ;;
            *) clean purge "${parent}/${name}" "${desc} 舊版本 ${name}" ;;
        esac
    done <<EOF
${list}
EOF
}

# Kotlin LSP workspace 索引：每個開過的專案一份（workspaces/<hash>/index/...）。
#   不用 clean_older：LSP 只改深層的檔案，<hash> 本身的 mtime 不會跟著變，天天在用的專案也會被判成舊的。
#   改成整個目錄裡沒有任何項目在 N 天內改過，才把該 workspace 刪掉。
clean_idle_workspaces() {
    local ws="$1" days="$2" desc="$3"
    if [ -L "$ws" ]; then
        log_skip "是 symlink，為安全起見略過：${desc} — ${ws}"
        return 0
    fi
    if [ ! -d "$ws" ]; then
        log_skip "不存在，略過：${desc}"
        return 0
    fi
    local mins found=false d
    mins=$(days_to_min "$days")
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        [ -z "$(find "$d" -mmin "-${mins}" -print -quit 2>/dev/null)" ] || continue
        found=true
        clean purge "$d" "${desc} $(basename "$d")（${days} 天內沒有更新）"
    done <<EOF
$(find "$ws" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)
EOF
    [ "$found" = true ] || log_skip "沒有超過 ${days} 天沒更新的${desc}"
}

# Robolectric 依 Android SDK 版本下載的 android-all／android-all-instrumented jar（每版約 100–200 MB）。
#   只刪這兩個 artifact（名稱完全相符）；org/robolectric 底下其他 artifact 與 ~/.m2 的其他套件可能是 mvn install 的本機套件，不碰。
clean_robolectric_android_all() {
    local rl="$1" desc="Robolectric android-all" found=false name
    if [ -L "$rl" ]; then
        log_skip "是 symlink，為安全起見略過：${desc} — ${rl}"
        return 0
    fi
    if [ ! -d "$rl" ]; then
        log_skip "不存在，略過：${desc}"
        return 0
    fi
    for name in android-all android-all-instrumented; do
        [ -e "${rl}/${name}" ] || [ -L "${rl}/${name}" ] || continue
        found=true
        clean purge "${rl}/${name}" "${desc} ${name}"
    done
    [ "$found" = true ] || log_skip "沒有 android-all，略過：${desc}"
}

# avd_configs  印出每台 AVD 的 config.ini 路徑，一行一個；有任何地方讀不到就印出那個路徑並回 1。
#   「讀不到」不能當成「沒有 AVD」：目錄可能搬到沒掛載的外接碟。環境變數與預設位置全部都找，
#   官方的搜尋順序是 ANDROID_AVD_HOME、ANDROID_USER_HOME/avd、~/.android/avd，其餘是舊版工具認的。
avd_configs() {
    local v dir parent ini cfg list
    for v in ANDROID_AVD_HOME ANDROID_USER_HOME ANDROID_EMULATOR_HOME ANDROID_SDK_HOME ANDROID_PREFS_ROOT; do
        [ -z "${!v:-}" ] || [ -d "${!v}" ] || { printf '%s\n' "${!v}"; return 1; }
    done
    while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        parent=$(dirname "$dir")
        if [ ! -d "$dir" ]; then
            # 確定沒有這個目錄才算沒有 AVD；斷掉的 symlink、上層讀不到都算讀不到
            if [ ! -e "$dir" ] && [ ! -L "$dir" ]; then
                if [ -d "$parent" ]; then
                    [ ! -x "$parent" ] || continue
                elif [ ! -e "$parent" ] && [ ! -L "$parent" ]; then
                    continue
                fi
            fi
            printf '%s\n' "$dir"; return 1
        fi
        # -H：目錄本身是 symlink 時要跟進去。.avd 底下有快照等大檔，不往裡面找
        list=$(find -H "$dir" -name '*.avd' -prune -print -o -name '*.ini' -print 2>/dev/null) \
            || { printf '%s\n' "$dir"; return 1; }
        while IFS= read -r ini; do
            case "$ini" in
                '') continue ;;
                *.avd) printf '%s/config.ini\n' "$ini"; continue ;;
            esac
            # .ini 的 path= 可以把 AVD 指到別處
            cfg=$(sed -n 's/^path[[:space:]]*=[[:space:]]*//p' "$ini" 2>/dev/null | tr -d '\r')
            [ -n "$cfg" ] || { printf '%s\n' "$ini"; return 1; }
            printf '%s/config.ini\n' "$cfg"
        done <<EOF
${list}
EOF
    done <<EOF
${HOME}/.android/avd
${ANDROID_AVD_HOME:-}
${ANDROID_USER_HOME:+${ANDROID_USER_HOME}/avd}
${ANDROID_EMULATOR_HOME:+${ANDROID_EMULATOR_HOME}/avd}
${ANDROID_SDK_HOME:+${ANDROID_SDK_HOME}/avd}
${ANDROID_SDK_HOME:+${ANDROID_SDK_HOME}/.android/avd}
${ANDROID_PREFS_ROOT:+${ANDROID_PREFS_ROOT}/.android/avd}
EOF
}

# Android system-images（每個 2–8 GB）：同一種（<tag>/<abi>）只保留版本最新的一個。
#   有 AVD 在用的、名稱不是純數字版本的（37.2-beta3 等）、沒有 system.img 的（安裝不完整，也不參與比較）一律保留；
#   任何一個 AVD 讀不出用哪個映像就整項略過。
clean_old_system_images() {
    local root="$1" desc="Android system-image" tab='	' cfgs cfg image inuse=" " list="" path rel ver group newest
    if [ -L "$root" ] || [ ! -d "$root" ]; then
        log_skip "不存在或是 symlink，略過：${desc}（${root}）"
        return 0
    fi
    if ! cfgs=$(avd_configs); then
        log_warn "讀不到 AVD 設定，不確定哪些映像還在用，${desc} 整項略過：$(tail -n 1 <<< "$cfgs")"
        return 0
    fi
    while IFS= read -r cfg; do
        [ -n "$cfg" ] || continue
        image=$(sed -n 's/^image\.sysdir\.1[[:space:]]*=[[:space:]]*//p' "$cfg" 2>/dev/null | tr -d '\r')
        image="${image%/}"
        case "$image" in
            *system-images/*/*/*) inuse="${inuse}${image##*system-images/} " ;;
            *) log_warn "讀不出這個 AVD 用哪個映像，${desc} 整項略過：${cfg}"; return 0 ;;
        esac
    done <<EOF
$(sort -u <<< "$cfgs")
EOF

    for path in "$root"/android-*/*/*; do
        [ -d "$path" ] && [ ! -L "$path" ] || continue
        rel="${path#"${root}"/}"
        ver="${rel%%/*}"; ver="${ver#android-}"; group="${rel#*/}"
        if ! [[ "$ver" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
            log_info "${desc}：不是正式版本號，保留 ${rel}"
            continue
        fi
        if [ ! -f "${path}/system.img" ]; then
            log_info "${desc}：沒有 system.img，安裝不完整，保留 ${rel}"
            continue
        fi
        list="${list}${group}${tab}${ver}
"
    done
    while IFS="$tab" read -r group ver; do
        [ -n "$group" ] || continue
        rel="android-${ver}/${group}"
        newest=$(awk -F'\t' -v g="$group" '$1 == g {print $2}' <<< "$list" | sort -V | tail -n 1)
        if [ "$ver" = "$newest" ]; then
            log_info "${desc}：保留最新版 ${rel}"
        else
            case "$inuse" in
                *" ${rel} "*) log_info "${desc}：有 AVD 在用，保留 ${rel}" ;;
                *) clean purge "${root}/${rel}" "${desc} 舊版本 ${rel}" ;;
            esac
        fi
    done <<EOF
${list}
EOF
}

# Kotlin／Android：舊版工具鏈與 IDE 快取，清了只是下次用到時重新下載或重建索引
tier_b_kotlin_android() {
    skip_if_busy "" "Kotlin/Native 舊版本" gradle_daemon kotlin_daemon android_studio intellij \
        || keep_newest_versions "${HOME}/.konan" 'kotlin-native-prebuilt-*' "Kotlin/Native 工具鏈"

    local ws="${HOME}/Library/Caches/JetBrains/IntelliJServer/workspaces"
    skip_if_busy "$ws" "Kotlin LSP workspace 索引" kotlin_lsp \
        || clean_idle_workspaces "$ws" 14 "Kotlin LSP workspace 索引"

    local rl="${HOME}/.m2/repository/org/robolectric"
    skip_if_busy "" "Robolectric android-all" gradle_daemon android_studio intellij \
        || clean_robolectric_android_all "$rl"
}

# 來自 Mole（tw93/mole lib/clean/dev.sh）的開發工具快取：全部是下載或建置快取，清了會重新下載或重建，
# 不含設定、憑證或使用者資料。每行「HOME 底下的相對路徑|描述」，直接刪路徑（理由同 Yarn：不依賴工具版本）。
tier_b_dev_tool_caches() {
    local rel desc
    while IFS='|' read -r rel desc; do
        [ -n "$rel" ] || continue
        clean purge "${HOME}/${rel}" "$desc"
    done <<'EOF'
.cache/node/corepack|Corepack 下載的套件管理器
.cache/node-gyp|node-gyp 標頭檔快取
.node-gyp|node-gyp 舊版標頭檔快取
.cache/typescript|TypeScript 型別定義快取
.cache/electron|Electron 下載快取
.turbo/cache|Turborepo 快取
.vite/cache|Vite 快取
.cache/vite|Vite 全域快取
.cache/webpack|webpack 快取
.parcel-cache|Parcel 快取
.cache/eslint|ESLint 快取
.cache/prettier|Prettier 快取
Library/Caches/pip|pip 快取
.pyenv/cache|pyenv 下載快取
.cache/poetry|Poetry 快取
Library/Caches/pypoetry/artifacts|Poetry artifacts 快取
Library/Caches/pypoetry/cache|Poetry 套件快取
.cache/ruff|Ruff 快取
.cache/mypy|mypy 快取
.pytest_cache|pytest 快取
.rbenv/cache|rbenv 下載快取
.gem/specs|RubyGems spec 快取
.bundle/cache|Bundler 快取
.rustup/downloads|rustup 下載快取
.kube/cache/discovery|kubectl discovery 快取
.kube/cache/http|kubectl HTTP 快取
.cache/pre-commit|pre-commit hook 環境快取
.expo/expo-go|Expo Go 快取
.expo/android-apk-cache|Expo Android APK 快取
.expo/ios-simulator-app-cache|Expo iOS 模擬器 app 快取
.expo/native-modules-cache|Expo native modules 快取
.expo/schema-cache|Expo schema 快取
.expo/template-cache|Expo template 快取
.expo/versions-cache|Expo versions 快取
EOF

    # Android（Mole 的 clean_dev_mobile）：SDK 下載快取與舊版 AGP 的 build cache；
    # Android Studio 自己的快取在它開著時會用到，所以宣告擁有者
    if ! skip_if_busy "${HOME}/.android/cache" "Android SDK／build 快取" android_studio intellij gradle_daemon kotlin_daemon emulator; then
        clean purge "${HOME}/.android/cache"       "Android SDK 快取"
        clean purge "${HOME}/.android/build-cache" "Android build 快取"
    fi
    # 每個版本（含舊版本）都只清空可重建的 caches、index、tmp，不整個刪版本目錄：
    #   同層的 LocalHistory 是 IDE 的本機修改歷史（含未 commit 的改動），無法重建，不碰
    local d sub
    for d in "${HOME}"/Library/Caches/Google/AndroidStudio*; do
        [ -d "$d" ] || continue
        if [ -L "$d" ]; then
            log_skip "是 symlink，為安全起見略過：Android Studio 快取 $(basename "$d") — ${d}"
            continue
        fi
        skip_if_busy "$d" "Android Studio 快取 $(basename "$d")" android_studio && continue
        for sub in caches index tmp; do
            [ -e "${d}/${sub}" ] || [ -L "${d}/${sub}" ] || continue
            clean empty "${d}/${sub}" "Android Studio 快取 $(basename "$d")/${sub}"
        done
    done

    local spm="${HOME}/.cache/swift-package-manager"
    skip_if_busy "$spm" "SwiftPM 全域快取" xcode xcodebuild \
        || clean purge "$spm" "SwiftPM 全域快取"

    # 其他平台的 DeviceSupport（Mole 的 clean_xcode_device_support 涵蓋的平台），規則與 iOS／watchOS 相同
    local plat ds
    for plat in macOS tvOS visionOS xrOS; do
        ds="${HOME}/Library/Developer/Xcode/${plat} DeviceSupport"
        skip_if_busy "$ds" "${plat} DeviceSupport" xcode \
            || clean_older "$ds" 90 "${plat} DeviceSupport"
    done
}

run_tier_b() {
    log_info "=== caches：套件、瀏覽器與 IDE 快取（會重新下載或重建） ==="
    tier_b_packages
    tier_b_playwright_report
    tier_b_xcode_browsers
    tier_b_kotlin_android
    tier_b_dev_tool_caches
}

# ============================================================
# simulators：--simulators，刪除模擬器（含裡面的 app 與資料）、runtime 與舊系統映像
# ============================================================

# simctl_runtime_delete <選項>  `xcrun simctl runtime delete <選項>`；沒有符合的 runtime 時 simctl 回 2 並印
#   「No matching images found to delete」，這種情況記 SKIP，不算失敗
simctl_runtime_delete() {
    local opt="$1" desc="$2"
    local cmd_text="xcrun simctl runtime delete ${opt}"
    if [ "$DRY_RUN" = true ]; then
        log_info "[DRY-RUN] 會執行 \`${cmd_text}\`（${desc}；大小以 simctl 實際刪除為準，未計入總量）"
        return 0
    fi
    local out nomatch
    if out=$(xcrun simctl runtime delete "$opt" 2>&1); then
        printf '%s\n' "$out" >> "${LOG_FILE}"
        log_info "✓ 已執行 \`${cmd_text}\`（${desc}）"
    else
        printf '%s\n' "$out" >> "${LOG_FILE}"
        case "$out" in *'No matching images found'*) nomatch=true ;; *) nomatch=false ;; esac
        if [ "$nomatch" = true ]; then
            log_skip "沒有${desc}，\`${cmd_text}\` 沒有刪任何東西"
        else
            log_error "✗ 指令失敗：\`${cmd_text}\`（${desc}），輸出見 ${LOG_FILE}"
        fi
    fi
}

# keep_simulator <名稱>  在 --keep-simulator 清單裡回 0
keep_simulator() {
    case "
${KEEP_SIMULATORS}" in
        *"
$1
"*) return 0 ;;
    esac
    return 1
}

# ios_devices <simctl list devices 的輸出>  每台印一行「UDID<TAB>名稱」。名稱本身可以有括號（iPad Pro (11-inch)）
ios_devices() {
    local line re='^ +(.+) \(([0-9A-Fa-f-]{36})\) \('
    while IFS= read -r line; do
        if [[ "$line" =~ $re ]]; then
            printf '%s\t%s\n' "${BASH_REMATCH[2]}" "${BASH_REMATCH[1]}"
        fi
    done <<< "$1"
}

# keep_simulators_exist  --keep-simulator 的每個名稱都找得到才回 0。打錯字時照刪，會刪到使用者要留的那一台
keep_simulators_exist() {
    [ -n "$KEEP_SIMULATORS" ] || return 0
    local names="" f list keep missing=""
    if have xcrun && [ "$DISABLE_TOOL_COMMANDS" != true ] && list=$(xcrun simctl list devices 2>>"${LOG_FILE}"); then
        names="$(ios_devices "$list" | tr '\t' '\n')
"
    fi
    for f in "${HOME}"/.android/avd/*.ini; do
        [ -e "$f" ] || continue
        names="${names}$(basename "$f" .ini)
"
    done
    while IFS= read -r keep; do
        [ -n "$keep" ] || continue
        case "
${names}" in
            *"
${keep}
"*) ;;
            *) missing="${missing:+${missing}、}${keep}" ;;
        esac
    done <<< "$KEEP_SIMULATORS"
    [ -n "$missing" ] || return 0
    log_error "--keep-simulator 找不到：${missing}。模擬器這一類整個不清；目前有：$(sort -u <<< "$names" | sed '/^$/d' | tr '\n' '|' | sed 's/|$//; s/|/、/g')"
    return 1
}

# iOS 模擬器：simctl 管理模擬器狀態，不直接刪 CoreSimulator/Devices 目錄；
#   有開機中的模擬器（可能是 xcodebuild test 在背景跑）就整項跳過，不關機
tier_d_ios_simulators() {
    if ! have xcrun; then
        log_skip "沒有 xcrun，略過 iOS 模擬器"
        return 0
    fi
    local devices="${HOME}/Library/Developer/CoreSimulator/Devices"
    skip_if_busy "$devices" "iOS 模擬器與 runtime" xcode simulator booted_sim xcodebuild && return 0
    tools_disabled "xcrun simctl list devices、xcrun simctl delete all、xcrun simctl runtime delete" && return 0

    local list busy_sim
    if ! list=$(xcrun simctl list devices 2>>"${LOG_FILE}"); then
        log_warn "\`xcrun simctl list devices\` 失敗，無法確認有沒有開機中的模擬器，iOS 模擬器整項略過"
        return 0
    fi
    # 不用 printf | grep -q：輸出大於 pipe buffer 時 grep 提早結束，printf 收到 SIGPIPE，
    #   pipefail 下整條 pipeline 判成「沒找到」，就會刪掉開機中的模擬器
    case "$list" in
        *'(Booted)'*|*'(Booting)'*|*'(Shutting Down)'*) busy_sim=true ;;
        *) busy_sim=false ;;
    esac
    if [ "$busy_sim" = true ]; then
        log_skip "有開機中的 iOS 模擬器，iOS 模擬器與 runtime 整項略過（先關掉模擬器或等測試跑完）"
        return 0
    fi
    local udid name found=false
    if [ -z "$KEEP_SIMULATORS" ]; then
        while IFS='	' read -r udid name; do
            [ -z "$udid" ] || log_info "iOS 模擬器：目前有 ${name}（${udid}）"
        done <<< "$(ios_devices "$list")"
        run_tool "所有 iOS 模擬器（含裡面的 app 與資料）" "$devices" xcrun simctl delete all
    else
        # 逐台用 UDID 刪：只刪清單上認得出來、又沒有要保留的
        while IFS='	' read -r udid name; do
            [ -n "$udid" ] || continue
            if keep_simulator "$name" || keep_simulator "$udid"; then
                log_info "iOS 模擬器：保留 ${name}（${udid}）"
                continue
            fi
            found=true
            run_tool "iOS 模擬器 ${name}（含裡面的 app 與資料）" "${devices}/${udid}" xcrun simctl delete "$udid" < /dev/null
        done <<< "$(ios_devices "$list")"
        [ "$found" = true ] || log_skip "沒有其他 iOS 模擬器要刪"
    fi
    simctl_runtime_delete --unusable "無法使用的模擬器 runtime"
    simctl_runtime_delete --outdated "已有更新版本的模擬器 runtime"
}

# avd_data_dirs <.ini>  印出這台 AVD 現在存在的資料目錄，一行一個：path= 是完整路徑，家目錄改名或搬家後會失效，
#   這時有效的是相對於 ~/.android 的 path.rel=，所以兩個都看。.ini 讀不到、或 path= 不只一行（不知道哪個算數）回 1
avd_data_dirs() {
    local text path rel d
    text=$(cat "$1" 2>/dev/null) || return 1
    path=$(sed -n 's/^path[[:space:]]*=[[:space:]]*//p' <<< "$text" | sed 's/[[:space:]]*$//')
    rel=$(sed -n 's/^path\.rel[[:space:]]*=[[:space:]]*//p' <<< "$text" | sed 's/[[:space:]]*$//')
    [ "$(grep -c . <<< "$path")" -le 1 ] && [ "$(grep -c . <<< "$rel")" -le 1 ] || return 1
    for d in "$path" "${rel:+${HOME}/.android/${rel}}"; do
        [ -n "$d" ] || continue
        if [ -e "$d" ] || [ -L "$d" ]; then printf '%s\n' "$d"; fi
    done
}

# holds_kept_avd <目錄>  是要保留的資料目錄、或包含它就回 0。用 -ef 比 inode，不比字串：
#   macOS 預設不分大小寫，同一個目錄可以寫成不同的字串。KEPT_AVD_DIRS 是實體路徑，一行一個
holds_kept_avd() {
    local d
    while IFS= read -r d; do
        [ -n "$d" ] || continue
        while :; do
            [ ! "$d" -ef "$1" ] || return 0
            [ "$d" != / ] || break
            d=$(dirname "$d")
        done
    done <<< "$KEPT_AVD_DIRS"
    return 1
}

# clean_other_avds <avd 目錄>  刪掉沒有要保留的 AVD。AVD 名稱是 .ini 的檔名，資料目錄不一定同名，
#   所以先確認每一台要保留的資料實際在哪裡，有一台找不到就整項不刪。
#   只處理第一層的 .ini 與 .avd，其他（例如 gradle-managed）不動
clean_other_avds() {
    local avd="$1" f name d dirs phys left found=false
    KEPT_AVD_DIRS=""
    for f in "$avd"/*.ini; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        keep_simulator "$(basename "$f" .ini)" || continue
        phys=""
        if dirs=$(avd_data_dirs "$f"); then
            while IFS= read -r d; do
                phys=$(norm_phys "$d")
                [ -n "$phys" ] || break
                KEPT_AVD_DIRS="${KEPT_AVD_DIRS}${phys}
"
            done <<< "$dirs"
        fi
        if [ -z "$phys" ]; then
            log_warn "找不到要保留的 AVD 資料放在哪裡，Android AVD 整項略過：${f}"
            return 0
        fi
    done
    for f in "$avd"/*.avd; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        if keep_simulator "$(basename "$f" .avd)" || holds_kept_avd "$f"; then
            log_info "Android AVD：保留 $(basename "$f")"
            continue
        fi
        found=true
        clean purge "$f" "Android AVD $(basename "$f")（含快照與模擬器內資料）"
    done
    # 資料還在就留著 .ini，不然 Device Manager 看不到那台，也就沒辦法再處理。
    #   dry-run 時資料都還在，改看上面那一輪會不會刪它，預覽才會和實際一致
    for f in "$avd"/*.ini; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        name=$(basename "$f" .ini)
        if keep_simulator "$name"; then
            log_info "Android AVD：保留 ${name}.ini"
            continue
        fi
        left=""
        dirs=$(avd_data_dirs "$f") || left="讀不出位置"
        while IFS= read -r d; do
            [ -n "$d" ] || continue
            [ -e "$d" ] || [ -L "$d" ] || continue
            if [ "$DRY_RUN" = true ] && [ ! -L "$d" ] && [ "$(dirname "$d")" -ef "$avd" ]; then
                case "$d" in
                    *.avd) keep_simulator "$(basename "$d" .avd)" || holds_kept_avd "$d" || continue ;;
                esac
            fi
            left="$d"
        done <<< "${avd}/${name}.avd
${dirs}"
        if [ -n "$left" ]; then
            log_skip "Android AVD：資料不在這次要刪的範圍（${left}），保留 ${name}.ini"
            continue
        fi
        found=true
        clean purge "$f" "Android AVD ${name}.ini"
    done
    [ "$found" = true ] || log_skip "沒有其他 Android AVD 要刪"
}

# Android：舊版 system-images 與 AVD。沒有 --keep-simulator 時整個 ~/.android/avd 清空
#   （每台模擬器的 .avd 目錄與 .ini，含快照與模擬器內資料）。
#   system-images 排在 AVD 前面：先刪 AVD 的話，原本有 AVD 在用的映像會變成沒人用而被刪，預覽時卻沒列出來
tier_d_android() {
    local images="${HOME}/Library/Android/sdk/system-images"
    skip_if_busy "" "Android system-images 舊版本" android_studio emulator gradle_daemon \
        || clean_old_system_images "$images"

    local avd="${HOME}/.android/avd" f
    skip_if_busy "$avd" "Android AVD" android_studio emulator && return 0
    if [ -n "$KEEP_SIMULATORS" ]; then
        clean_other_avds "$avd"
        return 0
    fi
    for f in "$avd"/*.ini; do
        [ ! -e "$f" ] || log_info "Android AVD：目前有 $(basename "$f" .ini)"
    done
    clean empty "$avd" "Android 模擬器 AVD（含快照與模擬器內資料）"
}

run_tier_d() {
    log_info "=== simulators：模擬器（含裡面的 app 與資料）、runtime 與系統映像 ==="
    keep_simulators_exist || return 0
    tier_d_ios_simulators
    tier_d_android
}

# ============================================================
# projects：--projects [DIR]
# ============================================================

# is_stale <path>  mtime 超過 STALE_DAYS 天回 0
is_stale() {
    [ -n "$(find "$1" -maxdepth 0 -mmin "+$(days_to_min "$STALE_DAYS")" 2>/dev/null)" ]
}

scan_project_dir() {
    local root="$1"
    if [ ! -d "$root" ]; then
        log_warn "專案目錄不存在：${root}"
        return 0
    fi
    # ~、/、~ 的上層與 ~/Library 都不是專案目錄：底下有編輯器外掛、npx 快取、app 資料等
    # 帶 package.json 的東西，照規則掃會把它們的 node_modules 當成專案產物刪掉。
    local phys; phys=$(norm_phys "$root")
    if is_home_or_above "$root"; then
        log_error "拒絕掃描 ${root}：這是 /、~ 或 ~ 的上層目錄，不是專案目錄。請改指定實際放專案的資料夾"
        return 0
    fi
    case "${phys}/" in
        "${HOME_P}/Library/"*)
            log_error "拒絕掃描 ${root}：~/Library 底下不是專案目錄。請改指定實際放專案的資料夾"
            return 0 ;;
    esac
    case "$(norm_text "$root")/" in
        "${HOME_T}/Library/"*)
            log_error "拒絕掃描 ${root}：~/Library 底下不是專案目錄。請改指定實際放專案的資料夾"
            return 0 ;;
    esac
    log_info "掃描 ${root}（maxdepth 4，門檻 ${STALE_DAYS} 天）"

    local manifest dir target ref found=false
    while IFS= read -r manifest; do
        [ -n "$manifest" ] || continue
        dir=$(dirname "$manifest")
        case "$(basename "$manifest")" in
            pubspec.yaml)
                # .dart_tool 來自 Mole（lib/clean/caches.sh 的專案快取）：pub get 與 build 產生，flutter run／pub get 會重建
                for target in "${dir}/build" "${dir}/.dart_tool"; do
                    [ -d "$target" ] || continue
                    is_stale "$target" || continue
                    # pub get／flutter run／重新 build 只改深層的檔案，目錄本身的 mtime 不會跟著變；
                    #   整棵樹都沒有 N 天內更新的項目才算久未使用。find 找到第一個新檔就停，
                    #   只有整棵樹都舊（接著就要刪、clean 也會 du 一次）時才會走完
                    if [ -n "$(find "$target" -mmin "-$(days_to_min "$STALE_DAYS")" -print -quit 2>/dev/null)" ]; then
                        continue
                    fi
                    found=true
                    clean purge "$target" "Flutter $(basename "$target")（${STALE_DAYS} 天未更新）" "$root"
                done
                ;;
            package.json)
                target="${dir}/node_modules"
                [ -d "$target" ] || continue
                ref="${target}/.package-lock.json"
                [ -e "$ref" ] || ref="$target"
                is_stale "$ref" || continue
                found=true
                clean purge "$target" "node_modules（${STALE_DAYS} 天未安裝）" "$root"
                ;;
        esac
    done <<EOF
$(find "$root" -mindepth 1 -maxdepth 4 \( -name '.*' -o -name node_modules -o -name build -o -name Pods \) -prune \
    -o \( -name pubspec.yaml -o -name package.json \) -type f -print 2>/dev/null)
EOF
    [ "$found" = true ] || log_skip "${root} 底下沒有超過 ${STALE_DAYS} 天的 build/、.dart_tool 或 node_modules"
}

run_tier_c() {
    log_info "=== projects：專案內久未動過的 build/、.dart_tool 與 node_modules ==="
    # 用 read -a 切冒號：不經過 pathname expansion，--projects "~/p*" 這類參數不會被 glob 展開
    local dirs=() d
    IFS=':' read -r -a dirs <<< "$PROJECT_DIRS"
    for d in ${dirs[@]+"${dirs[@]}"}; do
        [ -n "$d" ] && scan_project_dir "$d"
    done
}

# large_rows <根目錄> <種類> <目錄...>  把至少 100 MiB 的目錄加進 LARGE_ROWS：
#   KB<TAB>判斷<TAB>種類<TAB>依據<TAB>路徑。量不到、讀不到的要說出來，不能看起來像沒有大目錄。
large_rows() {
    local root="$1" kind="$2" path="$1" out kb part found="" tab='	'
    shift 2
    # 上層讀不到時 -e 也是假的，所以往上找到存在的那一層，確定讀得到才算真的沒有
    while [ ! -e "$path" ] && [ ! -L "$path" ]; do path=$(dirname "$path"); done
    if [ "$path" != "$root" ]; then
        if [ -L "$path" ] || { [ -d "$path" ] && [ ! -x "$path" ]; }; then
            log_warn "${kind}：讀不到，沒有檢查：${path}"
        fi
        return 0
    fi
    if [ -L "$root" ] || [ -n "$(symlink_parent "$root")" ]; then
        log_warn "${kind}：路徑是 symlink 或經過 symlink，沒有檢查：${root}"; return 0
    fi
    if [ ! -r "$root" ] || [ ! -x "$root" ]; then
        log_warn "${kind}：讀不到，沒有檢查：${root}"; return 0
    fi
    for path in "$@"; do
        [ -d "$path" ] || continue
        if [ -L "$path" ]; then
            log_warn "${kind}：是 symlink，沒有檢查：${path}"; continue
        fi
        [ -z "$(symlink_parent "$path")" ] || continue   # 中間層是 symlink，large_image_layers 已提醒
        if ! [[ "${path##*/}" =~ ^[A-Za-z0-9._+-]+$ ]]; then
            log_warn "${kind}：名稱含特殊字元，沒有列入：$(printf '%q' "$path")"; continue
        fi
        part=""
        out=$(du -sk "$path" 2>/dev/null) || part="；有讀不到的內容，實際更大"
        [ -d "$path" ] || continue
        kb="${out%%[!0-9]*}"; kb="${kb:-0}"
        if [ "$kb" -lt 102400 ]; then
            [ -z "$part" ] || log_warn "${kind}：無法完整量測，沒有列入：${path}"
            continue
        fi
        found="${found}${kb}${tab}${path}${tab}${part}
"
    done
    # 量大小要幾十秒，session 的狀態量完才讀，途中 resume 的才看得到
    [ "$kind" != "Claude scratchpad" ] || large_claude_state
    while IFS="$tab" read -r kb path part; do
        [ -n "$kb" ] || continue
        large_verdict "$kind" "$path"
        LARGE_ROWS="${LARGE_ROWS}${kb}${tab}${VERDICT}${tab}${kind}${tab}${WHY}${part}${tab}${path}
"
    done <<< "$found"
}

large_claude_state() {
    claude_owned_pads
    LARGE_CLAUDE_WHY=""
    claude_used_files || LARGE_CLAUDE_WHY="lsof 沒有輸出，無法確認有沒有程式在用"
    claude_open_sessions
    [ -n "$LARGE_CLAUDE_WHY" ] || LARGE_CLAUDE_WHY=$(claude_blocked true)
}

# 系統映像在第三層；前兩層讀不到或是 symlink 時 glob 會展不開或跟進去，先在這裡提醒
large_image_layers() {
    local path
    for path in "$1"/* "$1"/*/*; do
        if [ -L "$path" ]; then
            log_warn "Android 系統映像：是 symlink，沒有檢查：${path}"
        elif [ -d "$path" ] && { [ ! -r "$path" ] || [ ! -x "$path" ]; }; then
            log_warn "Android 系統映像：讀不到，沒有檢查：${path}"
        fi
    done
}

# AVD 在用的映像放進 LARGE_AVDS；有讀不出來的，原因放進 LARGE_AVD_WHY
large_avds() {
    local cfgs cfg image
    LARGE_AVDS=" "; LARGE_AVD_WHY=""
    cfgs=$(avd_configs) || { LARGE_AVD_WHY="讀不到 AVD 設定，不知道有沒有 AVD 在用"; return 0; }
    while IFS= read -r cfg; do
        [ -n "$cfg" ] || continue
        image=$(sed -n 's/^image\.sysdir\.1[[:space:]]*=[[:space:]]*//p' "$cfg" 2>/dev/null | tr -d '\r')
        case "$image" in
            *system-images/*/*/*) image="${image#*system-images/}"; LARGE_AVDS="${LARGE_AVDS}${image%/} " ;;
            *) LARGE_AVD_WHY="有 AVD 讀不出用哪個映像：${cfg}" ;;
        esac
    done <<< "$cfgs"
}

# large_verdict <種類> <路徑>  把判斷放進 VERDICT、依據放進 WHY。不確定的一律是「自行確認」，不寫成可刪
large_verdict() {
    local name="${2##*/}" rel ref
    VERDICT="自行確認"
    case "$1" in
        "Claude scratchpad")
            WHY="$LARGE_CLAUDE_WHY"
            [ -z "$WHY" ] || return 0
            claude_keep "$2" "${name#.cleaning-}" "$(days_to_min "$CLAUDE_TMP_DAYS")" true
            case "$KEEP" in
                open) VERDICT="保留"; WHY="session 還開著" ;;
                recent) VERDICT="保留"; WHY="${CLAUDE_TMP_DAYS} 天內動過" ;;
                used) VERDICT="保留"; WHY="有程式在用" ;;
                unowned) WHY="查不到所屬 session，--apply 不會刪" ;;
                *) VERDICT="可刪"; WHY="session 已結束且閒置超過 ${CLAUDE_TMP_DAYS} 天；--apply 會刪" ;;
            esac ;;
        "Gradle 快取")
            VERDICT="可刪"; WHY="會重新下載或重建；--caches --apply 會連同整個 caches 一起刪" ;;
        "Android 系統映像")
            rel="${2#"${HOME}/Library/Android/sdk/system-images/"}"
            # 可刪與否照 --simulators 自己的 dry-run 結果，不另寫一套規則
            case "$LARGE_IMAGES" in
                *"會清除 Android system-image 舊版本 ${rel} — "*)
                    VERDICT="可刪"; WHY="不是最新版，也沒有 AVD 在用；--simulators --apply 會刪（模擬器也會一起刪）"; return 0 ;;
            esac
            case "$LARGE_AVDS" in *" ${rel} "*) VERDICT="保留"; WHY="有 AVD 在用"; return 0 ;; esac
            case "$LARGE_IMAGES" in
                *"保留最新版 ${rel}"$'\n'*) VERDICT="保留"; WHY="同一種映像的最新版" ;;
                *) WHY="${LARGE_AVD_WHY:-沒有 AVD 在用，但是預發行版或安裝不完整，--apply 不會刪}" ;;
            esac ;;
        *)
            ref=$(awk -v n=":${name}" 'substr($0, length($0) - length(n) + 1) == n {print substr($0, 1, length($0) - length(n)); exit}' <<< "$LARGE_REFS")
            ref="${ref//$'\t'/ }"
            if [ -n "$ref" ]; then
                VERDICT="保留"; WHY="專案有用到：${ref}"
            elif [ -n "$LARGE_REFS_WHY" ]; then
                WHY="$LARGE_REFS_WHY"
            else
                WHY="CLEAN_PROJECT_DIRS 的專案設定檔沒寫到這版，但可能是工具的預設版本；刪掉後用到時要重新下載"
            fi ;;
    esac
}

# 專案設定檔裡寫到的 Gradle 發行版與 NDK 版本，放進 LARGE_REFS（檔案:版本）
large_refs() {
    local dirs=() d found form bad before
    LARGE_REFS=""; LARGE_REFS_WHY=""
    if [ -z "${CLEAN_PROJECT_DIRS//:/}" ]; then
        LARGE_REFS_WHY="沒有設 CLEAN_PROJECT_DIRS，不知道哪些專案在用"
        return 0
    fi
    IFS=':' read -r -a dirs <<< "$CLEAN_PROJECT_DIRS"
    for d in ${dirs[@]+"${dirs[@]}"}; do
        [ -n "$d" ] || continue
        bad=false
        for form in "$(norm_text "$d")" "$(norm_phys "$d")"; do
            case "${form}/" in "${HOME_T}/Library/"*|"${HOME_P}/Library/"*) bad=true ;; esac
        done
        if [ "$bad" = true ] || [ ! -d "$d" ] || is_home_or_above "$d"; then
            LARGE_REFS_WHY="CLEAN_PROJECT_DIRS 有不能掃的目錄，專案沒有查完"
            log_warn "不存在，或是 ~、它的上層、~/Library 底下，沒有查專案：${d}"
            continue
        fi
        # 錯誤訊息寫進 log，log 變大就是有讀不到的；不看 exit code，因為 grep 沒找到也回 1
        before=$(wc -c < "$LOG_FILE")
        found=$(find -H "$d" -mindepth 1 \( -name '.*' -o -name node_modules -o -name build \) -prune -o -type f \
            \( -name gradle-wrapper.properties -o -name gradle.properties -o -name 'build.gradle*' -o -name '*.versions.toml' \) \
            -exec grep -HoE 'gradle-[0-9][0-9A-Za-z.-]*-(all|bin)|[0-9]+\.[0-9]+\.[0-9]{6,}' {} + 2>> "$LOG_FILE")
        if [ "$(wc -c < "$LOG_FILE")" -ne "$before" ]; then
            LARGE_REFS_WHY="有讀不到的專案目錄或設定檔，專案沒有查完"
            log_warn "有讀不到的專案目錄或設定檔（清單在 ${LOG_FILE}）：${d}"
        fi
        LARGE_REFS="${LARGE_REFS}${found}
"
    done
}

report_large_dev() {
    local kb verdict kind why path n=0 total sdk="${HOME}/Library/Android/sdk" pads="${CLAUDE_TMP_DIR}/s"
    # 掃描前先確認能寫，掃完才建檔：中途停止不會留下空檔案擋住重跑
    if [ -n "$OUTPUT_FILE" ]; then
        path=$(dirname "$OUTPUT_FILE")
        if [ -e "$OUTPUT_FILE" ] || [ -L "$OUTPUT_FILE" ] || [ ! -d "$path" ] || [ ! -w "$path" ]; then
            log_error "檔案已存在或無法建立，沒有執行：${OUTPUT_FILE}"
            return 0
        fi
    fi
    log_info "只列不刪：至少 100 MiB 的開發目錄，量大小可能要一分鐘"
    LARGE_ROWS=""
    large_refs
    large_avds
    LARGE_IMAGES="$(clean_old_system_images "${sdk}/system-images")
"
    large_rows "${HOME}/.gradle/caches" "Gradle 快取" "${HOME}/.gradle/caches"/*
    large_rows "${HOME}/.gradle/wrapper/dists" "Gradle 發行版" "${HOME}/.gradle/wrapper/dists"/*
    large_image_layers "${sdk}/system-images"
    large_rows "${sdk}/system-images" "Android 系統映像" "${sdk}/system-images"/*/*/*
    large_rows "${sdk}/ndk" "Android NDK" "${sdk}/ndk"/*
    # basic 不清這兩種位置，標成可刪就是錯的
    if [ -L "$CLAUDE_TMP_DIR" ] || unsafe_path "$CLAUDE_TMP_DIR"; then
        log_warn "Claude scratchpad：CLAUDE_TMP_DIR 是 symlink，或是 ~ 與它的上層，沒有檢查：${CLAUDE_TMP_DIR}"
    else
        # claude_keep 用實體路徑比對 lsof 的結果
        [ -L "$pads" ] || pads=$(cd "$pads" 2>/dev/null && pwd -P) || pads="${CLAUDE_TMP_DIR}/s"
        large_rows "$pads" "Claude scratchpad" "$pads"/* "$pads"/.cleaning-*
    fi

    LARGE_ROWS=$(LC_ALL=C sort -nr <<< "$LARGE_ROWS" | sed '/^$/d')
    total=$(grep -c . <<< "$LARGE_ROWS" || true)
    while IFS='	' read -r kb verdict kind why path; do
        [ -n "$kb" ] || continue
        n=$((n + 1))
        [ "$n" -gt 15 ] || log_info "$(human "$kb") [${verdict}] ${kind} — ${why} — ${path}"
    done <<< "$LARGE_ROWS"
    log_info "共 ${total} 個，畫面最多列 15 個"
    if [ -n "$OUTPUT_FILE" ]; then
        if (set -C; { printf '大小（MiB）\t判斷\t種類\t依據\t路徑\n'
             awk -F'\t' -v OFS='\t' 'NF {$1 = int($1 / 1024); print}' <<< "$LARGE_ROWS"; } > "$OUTPUT_FILE"); then
            log_info "全部結果：${OUTPUT_FILE}"
        else
            log_error "寫入失敗，內容不完整：${OUTPUT_FILE}"
        fi
    fi
}

if [ "$LARGE_DEV" = true ]; then
    report_large_dev
    [ "$HAD_ERROR" = false ] || exit 1
    exit 0
fi

# ============================================================
# 主流程
# ============================================================

if [ "$DRY_RUN" = true ]; then
    log_info "模式：DRY-RUN（只報告，不刪除；加 --apply 才會真的清）"
else
    log_info "模式：APPLY（會實際刪除）"
fi
log_info "開始前磁碟 /：$(free_space)"
log_blank

if [ "$DO_BASIC" = true ]; then
    run_tier_a
else
    log_skip "=== basic：未指定 --basic，略過 ==="
fi
log_blank

if [ "$DO_CACHES" = true ]; then
    run_tier_b
else
    log_skip "=== caches：未指定 --caches，略過 ==="
fi
log_blank

if [ -n "$PROJECT_DIRS" ]; then
    run_tier_c
elif [ "$PRESET_FULL" = true ]; then
    log_skip "=== projects：沒有設定 CLEAN_PROJECT_DIRS，略過 ==="
else
    log_skip "=== projects：未指定 --projects，略過 ==="
fi
log_blank

if [ "$DO_SIMULATORS" = true ]; then
    run_tier_d
else
    log_skip "=== simulators：未指定 --simulators，略過 ==="
fi
log_blank

# 本 script 自己的 log：只刪符合命名的舊檔；dry-run 只報告
if [ "$DRY_RUN" = true ]; then
    old_logs=$(find "${LOG_DIR}" -maxdepth 1 -name 'clean-dev-mac-*.log' -type f -mmin "+$(days_to_min "$KEEP_LOGS_DAYS")" 2>/dev/null | wc -l | tr -d ' ')
    log_info "[DRY-RUN] 會刪除 ${old_logs} 個超過 ${KEEP_LOGS_DAYS} 天的本 script log"
else
    find "${LOG_DIR}" -maxdepth 1 -name 'clean-dev-mac-*.log' -type f -mmin "+$(days_to_min "$KEEP_LOGS_DAYS")" -delete 2>/dev/null || true
fi

if [ "$DRY_RUN" = true ]; then
    log_info "可釋放（估計；官方指令項目以目錄大小計，為上限；brew、模擬器 runtime 與 code_sign_clone 未計入）：$(human "$TOTAL_FREED_KB")"
else
    log_info "已釋放（依目錄前後大小計；brew、模擬器 runtime 與 code_sign_clone 未計入）：$(human "$TOTAL_FREED_KB")"
fi
log_info "結束後磁碟 /：$(free_space)"
log_info "log：${LOG_FILE}"

if [ "$HAD_ERROR" = true ]; then
    exit 1
fi
exit 0
