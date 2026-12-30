# AGENTS.md

給在本 repo 工作的 AI coding agent。這裡只記程式碼與 `--help` 看不出來的慣例、理由與陷阱；
旗標、環境變數與預設值以 `mac/clean-dev-mac.sh --help` 為準，各項清理內容見 `mac/docs/usage.md`。

## 這個 repo 是什麼

清理開發機快取的 script，依平台分資料夾。各平台的 script 各自獨立，共通原則是預設只報告（dry-run），
加 `--apply` 才刪。新增平台時照 `mac/` 的結構：一支 script、`docs/`、`tests/`。

## 最高守則

驗證行為時只用 dry-run 或 `mac/tests/` 的沙盒；`--apply` 只在沙盒裡跑，絕不對真實 HOME 跑。
需要手動試 `--apply` 時，照 `mac/docs/usage.md` 的「沙盒測試」段落設好 `env -i` 與假 HOME。

## 安全不變式

改動 `mac/clean-dev-mac.sh` 時，以下每一條都要維持：

- 刪除只經過 `clean`／`clean_older`，唯一例外是 script 自己的 log 輪替；新增清理項目也呼叫這兩個函式，
  讓防呆與 read-back 集中在一處。外部清理指令執行前一律先檢查 `tools_disabled`（`run_tool` 已內建這個檢查）。
- `unsafe_path`（內部用 `is_home_or_above`）拒絕空字串、`/`、HOME 與 HOME 的上層，比對前先正規化並解析 symlink。
- `FLUTTER_ROOT` 要通過 `is_flutter_sdk`、`PUB_CACHE` 要通過 `is_pub_cache` 才清；明確設定的值驗不過就整項略過，
  不改找別的路徑。
- `--projects` 與 `CLEAN_PROJECT_DIRS`（都經 `scan_project_dir`）拒絕 `/`、HOME、HOME 的上層與 `~/Library` 底下，掃描時 prune 所有隱藏目錄。
- 要清的路徑本身是 symlink 就略過，不跟進去、也不刪 symlink 本身（`clean`／`clean_older` 的 `-L` 檢查）。
- 中間層 symlink 也略過：`clean`／`clean_older` 經 `symlink_parent` 從起點往下逐層查 `-L`，起點本身不查。
  起點預設是 HOME（HOME 可以是 symlink）；通過結構驗證的根目錄由呼叫端傳入當起點：pub cache（`is_pub_cache`，
  含預設的 `~/.pub-cache`）、Flutter SDK（`is_flutter_sdk`，含自動偵測的候選）、`--projects`（`scan_project_dir`）。
  不在起點底下的路徑不查（`/tmp`、`/var` 本身就是 symlink）。傳了起點，起點本身與它上面的 symlink 就不再檢查，
  所以新增清理項目時，只有根目錄先通過這類結構驗證才傳起點；沒有驗證函式的 HOME 底下路徑一律不傳。
- 擁有者 app 在跑時該項直接跳過（`skip_if_busy`／`owner_running`），不等待、不殺 process。
- 指定哪一類就只清哪一類（`--basic`／`--caches`／`--projects`／`--simulators`，`--preset` 是固定組合）；都沒指定時只清 basic。
  舊的 `--include-*` 會連 basic 一起清，所以報錯、不當同義。函式前綴對應：`tier_a_` basic、`tier_b_` caches、`tier_c` projects、`tier_d_` simulators。
- `--keep-simulator` 的任何一個名稱找不到，simulators 整類不清（`keep_simulators_exist`）；有保留清單時只刪認得出名稱、又不在清單上的，
  不用 `delete all`；AVD 只刪同名 `.ini` 明確指到、又和要保留的資料無關的（`clean_other_avds`），
  不改成「除了要保留的都刪」：要保留的 `.ini` 可能損壞或指錯，真正的資料會被當成別台刪掉；basic 也不跑 `simctl delete unavailable`。
- simulators 類的 iOS 模擬器與 runtime 只經 `xcrun simctl`，不直接刪 `CoreSimulator/Devices`；
  `simctl list devices` 有 `(Booted)`／`(Booting)`／`(Shutting Down)` 或查詢失敗就整項跳過，不關機。
  CoreSimulator 快取、XCTestDevices 與 simulators 類的 iOS 項目都把 `booted_sim`（`launchd_sim`）與 `xcodebuild` 列為擁有者；
  DerivedData、Products、`com.apple.dt.Xcode` 與 SwiftPM 快取也把 `xcodebuild` 列為擁有者（Xcode.app 沒開時的 `flutter build ipa`）。
- Android Studio 快取（`~/Library/Caches/Google/AndroidStudio*`）不分新舊版本，只清各版本的 `caches`／`index`／`tmp`，
  不整個刪版本目錄：同層的 `LocalHistory` 含未 commit 的改動，無法重建。
- Codex 版本名稱由 `codex_kind` 去掉平台後綴後整串比對，認不出來的判成 unknown 一律保留。
  `tier_a_codex_releases` 永遠保留 current 指向的版本與最新版（`codex_newest`；有穩定版時是最新穩定版），
  解析不到 current 就整項略過。
- Claude Code scratchpad（`s/<編號>`）只在確定所屬 session 已結束時才刪。目錄名是編號、不是 session id，
  對照只在對話紀錄的 `scratchpadDirectory`；有任何一個開著的 session 對不到就整項略過，不退回只看 mtime。
  沒有任何對話紀錄提到的編號也保留：可能屬於用另一個 `CLAUDE_CONFIG_DIR` 開的 session。
  `claude -p`（`entrypoint` 是 `sdk-cli`）沒有自己的 scratchpad，對不到是正常的（2026-12-28 實查近 3 天：互動 162 個全有、`-p` 119 個全無）。
- Claude Code 暫存逐份刪除前先改名成 `.cleaning-<原名>`、重查、再經 `clean` 刪，不能只在開頭判斷一次；
  登記檔要最後才讀，後面緊接著刪，量大小、`lsof`、掃整棵樹都排在它前面：
  刪數十 GB 要好幾分鐘，使用者會在途中 resume 舊 session，而 resume 沿用同一個編號、不更新目錄 mtime。
- 判斷「有沒有人在用」時，讀不到不等於沒有：`sessions` 目錄、登記檔、AVD 目錄或 `.ini` 讀不到就整項略過。
- Android system-images 只刪「同一種裡不是最新、也沒有 AVD 在用」的；有 AVD 讀不出映像就整項略過。
  排在刪 AVD 之前：順序反過來，預覽說「有 AVD 在用，保留」的映像會在實際執行時被刪。
  沒有 `system.img` 的映像不參與「最新」的比較，也不刪。
- `DISABLE_TOOL_COMMANDS=true` 時任何外部清理指令都不執行（`pgrep`、`lsof`、`du` 這類唯讀的系統工具照跑），連 `pnpm store path`、`go env` 這類查詢型呼叫也由
  `tools_disabled` 擋掉；`detect_flutter_root` 此時只認明確設定的 `FLUTTER_ROOT`。
  需要工具回傳路徑的項目，判斷要放在取路徑之前。

## 已知陷阱

- macOS（BSD）`find -mtime +N` 實測要超過 N+1 天才符合，與字面差一天。
  天數門檻一律用 `-mmin`，分鐘數由 `days_to_min` 換算。
- 必須相容 bash 3.2（macOS 內建 `/bin/bash`），不用 bash 4 語法：associative array 改用換行分隔的字串
  （例如 `codex_newest` 累積版本清單的寫法），`mapfile` 改用 heredoc 餵 `while IFS= read -r`，
  `${var,,}` 改用 `tr '[:upper:]' '[:lower:]'`。
  `set -u` 下取用空陣列會報 unbound variable，展開要寫成 `${arr[@]+"${arr[@]}"}`。
  UTF-8 locale 下，`$var` 後面直接接全形字元（如 `"（$v）"`、`"$v："`）會讓變數值變亂碼，
  變數後面接非 ASCII 字元時一律寫成 `${var}`。
  迴圈要累加或改寫外層變數（如 `TOTAL_FREED_KB`）時，逐行讀資料用 heredoc 而不是 pipe：pipe 讓 `while` 跑在 subshell，改動會遺失。
- script 開了 `set -o pipefail`：`printf '%s\n' "$var" | grep -q X` 在輸出大於 pipe buffer（約 64 KB）時，
  grep 找到就結束、printf 收到 SIGPIPE（141），整條 pipeline 判成失敗。安全判斷（例如有沒有開機中的模擬器）
  改用 `case "$var" in *X*)` 比對，不經 pipe。
- `/usr/bin/xcrun` 在 `env -i PATH=/usr/bin:/bin` 下仍然解析得到真實工具，所以一般沙盒靠
  `DISABLE_TOOL_COMMANDS=true` 保護真實機器；檢查外部指令參數的 t10 與 t19 的 iOS 案例改用不含 `/usr/bin` 的 PATH，
  開跑前確認每個工具都解析到假工具。
- `/opt/flutter` 是寫死在 `detect_flutter_root` 的候選，位於沙盒外。t10 在它存在時整支 SKIP
  （`OUTSIDE_FLUTTER_CANDIDATES`），每次 `--apply` 前先以相同參數跑 `preflight_flutter`，
  確認不會碰到沙盒外的 SDK；新增 apply 案例要照做。
- `du` 讀到無權限的子目錄會回非 0 但仍印出部分大小；`dir_kb` 已處理成保證只印一個整數。量大小一律用 `dir_kb`。
- `dart pub cache clean` 會連 `pub global` 裝的工具一起清掉，所以 `tier_b_pub_cache` 改用 `dart pub cache gc --force`，
  沒有 dart 或停用外部指令時退回路徑清理。gc 路徑刻意不清 `hosted-hashes`：gc 自己會刪掉被刪套件的 hash，
  若再清掉，保留下來的套件少了 hash，下次 `pub get` 會整包重新下載。
- 擁有者判斷（`owner_running`）看的是整台機器的 process 命令列，測試會產生假 Xcode／dart／flutter_tools process。
  同一台機器一次只跑一份 `mac/tests/run.sh`，跑的期間也別有其他命令列含這些字串的 process（包括等待迴圈的 `pgrep` pattern），
  否則 t05／t07 等會互相干擾出假 FAIL。

## 完成定義（改到刪除邏輯時）

- `shellcheck` 與 `bash -n` 對所有 `*.sh` 都是 0 warning。
- `bash mac/tests/run.sh` 全綠（SKIP 要說得出原因）。
- 新增的刪除分支要有測試斷言；會呼叫外部指令的分支要進 t10（`--keep-simulator` 的 simctl 呼叫在 t19）。
- 對每個新斷言做反向注入：暫時弄壞對應的 script 行為，確認測試會 FAIL，再還原。
- README 與 docs 裡的旗標、環境變數、天數語意都要和 `--help` 一致；行為改變時同一個 commit 一起改文件。

測試沙盒怎麼保證不碰真實 HOME，寫在 `mac/tests/lib.sh` 開頭；改測試基礎設施前先讀那段。

## CI

`test` job 必須在 macOS 上跑：script 依賴 BSD `find`、`pgrep`、`getconf DARWIN_USER_TEMP_DIR` 與 bash 3.2 的實際行為。
每週排程重跑一次，用來抓 macOS 映像更新造成的行為變化。job 內容見 `.github/workflows/ci.yml`。
