# macOS：`clean-dev-mac.sh`

清理 macOS 開發機上的快取與殘留。預設只報告，不刪任何東西。

完整說明（每一項的路徑、做法、擁有者 app、環境變數、排程範例）在 [docs/usage.md](docs/usage.md)；
哪些東西會在開發機上長大、怎麼手動清，在 [docs/disk-space-knowledge.md](docs/disk-space-knowledge.md)。

## 找出大型開發目錄

在 `mac/` 執行 `bash clean-dev-mac.sh --large-dev`，依占用量列出至少 100 MiB 的前 15 個目錄。
範圍包括 Claude 暫存的 `s/` 工作階段、Gradle 快取與 Wrapper 發行版、Android SDK 系統映像與 NDK 版本。
這份報告只列大小、位置與處理建議，不能搭配其他清理選項。已占用的空間可能包含使用中的專案或工具鏈。

## 逐筆檢查真機除錯資料與效能錄製

在 `mac/` 執行 `bash clean-dev-mac.sh --review-xcode` 可查看每筆大小、路徑與刪除影響。
加上 `--apply` 後輸入完整名稱才會永久刪除，直接按 Enter 保留。這個模式單獨執行，略過 A–D 級。
Instruments 目錄為 0 KB 或無法量測時會保留。一般 B 級仍會清除超過 90 天的 DeviceSupport。

## 安全設計

- **預設只報告**：不加 `--apply` 時只列出會清什麼、可釋放多少。
- **擁有者 app 在跑就跳過**：每個項目宣告自己的擁有者（Xcode、Chrome、Android Studio、Gradle daemon、
  flutter 指令等），其中一個在跑就跳過這一項，不等待。對照表見 [擁有者 app 跳過機制](docs/usage.md#擁有者-app-跳過機制)。
- **先驗證根目錄**：`HOME` 是空的、`/` 或不存在時直接以 exit code 2 結束。每個要刪的路徑先正規化，
  是 `/`、`~` 或 `~` 的上層目錄就不刪。`FLUTTER_ROOT`、`PUB_CACHE` 要通過結構檢查才清；
  `--projects` 拒絕 `~`、`/`、`~` 的上層目錄與 `~/Library` 底下。
- **symlink 一律略過**：要清的路徑本身是 symlink 時不跟進去，也不刪 symlink 本身；`~` 底下的路徑中間有一層是 symlink
  （例如 `~/.kube` 指到外接碟）時也略過，不跟著刪到 symlink 指的地方；`~` 本身、pub cache、Flutter SDK、
  `--projects` 這類通過檢查的根目錄本身或上面經過 symlink 不算（細節見 [安全檢查](docs/usage.md#安全檢查)）。
- **刻意不碰**：垃圾桶、Android NDK、仍可使用且沒有更新版本的 iOS simulator runtime、Claude desktop VM、
  Chrome 裝置端 AI 模型、Docker、Time Machine 本機快照、Xcode Archives、`~/Library/Application Support`
  底下的 app 資料。AVD 與所有 iOS 模擬器只在加 `--include-simulators`（D 級）時才清。這些要人判斷，手動步驟見 [docs/disk-space-knowledge.md](docs/disk-space-knowledge.md)
  與 [docs/application-support.md](docs/application-support.md)。

## 快速開始

以下指令都在 `mac/` 目錄執行。已經 clone 過（例如照根目錄 README 做過）的話，從 repo 根目錄 `cd mac` 就好，
不要再 clone 一次，否則會在 repo 裡多出一份巢狀的副本：

```bash
cd mac                                                   # 從 repo 根目錄
```

還沒 clone 的話，先 clone 再進 `mac/`：

```bash
git clone https://github.com/FatJohn/clean-dev-machine-cache.git
cd clean-dev-machine-cache/mac
```

進到 `mac/` 之後：

```bash
./clean-dev-mac.sh --include-caches                      # 先看 A + B 級會清什麼
./clean-dev-mac.sh --projects ~/your-projects            # 看 A + C 級，換成你放專案的目錄
./clean-dev-mac.sh --include-simulators                  # 看 A + D 級（所有模擬器）
./clean-dev-mac.sh --apply --include-caches              # 確認沒問題再真的刪
```

log 寫在 `~/logs/clean-dev-mac/`（可用 `LOG_DIR` 覆寫），`--apply` 時會刪掉超過 30 天的舊 log。
清之前先結束 Xcode、Chrome、Android Studio，否則對應項目會被跳過。

## 四個等級

| 等級 | 旗標 | 清什麼 | 代價 |
|---|---|---|---|
| A | 預設 | Chrome／Edge code_sign_clone、Xcode DerivedData／Products／應用程式快取、失效模擬器、CoreSimulator logs、Codex CLI 舊版本、已結束的 Claude Code session 的 scratchpad（閒置超過 1 天；查不到所屬 session 的保留）與其他暫存、Homebrew（`brew cleanup --prune=all`）、Codex runtime 安裝暫存、CoreSimulator 快取、XCTestDevices、Interface Builder 快取、JetBrains／gcloud／Azure CLI 的 log；AVD、Claude Code／Codex 對話紀錄只報告大小 | 沒有副作用，或只是重建成本 |
| B | `--include-caches` | npm、pnpm、Yarn、Bun、Go、.NET、Gradle、CocoaPods、SwiftPM（兩個位置）、pub cache、Flutter SDK artifacts、Dart analysis server、各平台舊的 DeviceSupport、Chrome／Edge／Cursor 快取、Kotlin/Native 的舊版本、Android Studio 快取（每個版本只清 `caches`／`index`／`tmp`，`LocalHistory` 不碰）、Android SDK／build 快取、沒有 AVD 在用的舊版 Android system-images、久未使用的 Kotlin LSP 索引、Robolectric 下載的 android-all、Corepack／node-gyp／pip／Poetry／Expo 等開發工具快取；Playwright 只報告 | 下次用到時重新下載 |
| C | `--projects DIR`，或設 `CLEAN_PROJECT_DIRS` 後加 `--include-projects` | DIR 底下久未動過（`--stale-days`，預設 30 天）的 Flutter `build/`、`.dart_tool` 與 `node_modules` | 下次打開專案要重新 build／install |
| D | `--include-simulators` | 所有 iOS 模擬器（`simctl delete all`，有開機中的就整項跳過）、無法使用或已過時的模擬器 runtime、所有 Android AVD；system-images 只報告大小 | 模擬器與裡面的 app、資料全失，要用時重建 |

各項目的路徑與做法見 [docs/usage.md 的「四個等級」](docs/usage.md#四個等級)。

## `tools/gpscan-summary.py`

分析 [GrandPerspective](https://grandperspectiv.sourceforge.net/) 存下的掃描檔（File → Save Scan Data），
印出目錄樹、最大檔案，以及 `node_modules`、`DerivedData`、`Caches` 等已知 pattern 的彙總，單位 GiB。
以下指令在 `mac/` 目錄執行：

```bash
tools/gpscan-summary.py scan.gpscan --depth 2 --min-size 5G
tools/gpscan-summary.py scan.gpscan --root ~/Library --depth 1
```

參數說明見 [docs/disk-space-knowledge.md](docs/disk-space-knowledge.md#grandperspective--toolsgpscan-summarypy)。

## 測試

```bash
bash tests/run.sh       # 在 mac/ 目錄執行；-v 印出每支測試的完整輸出
```

`run.sh` 用自己的位置找測試，從 repo 根目錄跑 `bash mac/tests/run.sh` 也可以。
每支測試都在 `mktemp -d` 建的沙盒裡用 `env -i` 執行，`HOME`、`LOG_DIR` 等路徑全部指到沙盒，
並設 `DISABLE_TOOL_COMMANDS=true`，不碰真實家目錄。例外是 `t10-tool-commands.sh`：它要檢查外部指令的呼叫參數，
所以設 `DISABLE_TOOL_COMMANDS=false`，改讓 PATH 只含假工具目錄、系統工具 symlink 目錄與 `/bin`（不含 `/usr/bin` 等會解析到真實清理工具的目錄），
開跑前先確認每個工具都解析到假工具。若 `/opt/flutter` 存在，`t10` 會整支 SKIP，避免偵測退化時碰到真實 SDK。
安全保證的細節寫在 `tests/lib.sh` 開頭。
擁有者 app 的判斷看的是整台機器的 process，所以測試時開著 Chrome／Edge 等，對應斷言會改成檢查「有跳過」。
`t12-simulators.sh` 專測 D 級、B 級的 Android 快取，以及 xcodebuild、IntelliJ、Kotlin compile daemon 擁有者與 A 級 AVD 只報告，改用沙盒裡的假 `pgrep`，不受真實機器上開著的 app 影響。

## 相容性

- macOS（用到 `getconf DARWIN_USER_TEMP_DIR`、`xcrun simctl`、`pgrep` 等；在 macOS 以外不保證能跑）
- bash 3.2（macOS 內建的 `/bin/bash`）
- `tools/gpscan-summary.py`：Python 3，只用標準函式庫
