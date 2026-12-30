# 使用說明：`clean-dev-mac.sh`

開發機上 Xcode、Chrome、Android Studio 隨時可能開著，也沒有「等它閒下來」這種時段。
所以這支 script 預設**只報告**，加 `--apply` 才刪；每個項目宣告自己的擁有者 app，擁有者在跑就**逐項跳過**，不等待。
Xcode Archives 一律不碰（要留著做 crash symbolication）；依賴快取要加 `--caches` 才清。
log 寫在 `~/logs/clean-dev-mac/`。

## 找出大型開發目錄

`./clean-dev-mac.sh --large-dev` 只列不刪：列出至少 100 MiB 的目錄，標出能不能刪與依據，畫面印最大的 15 個。
加 `--output FILE` 把全部結果另存成 TSV，可用 Numbers 或 Excel 逐列核對；檔案已存在就不執行，不會覆蓋。
這個模式只能單獨執行，和 `--apply` 或其他清理選項並用時以 exit code 2 結束。讀不到、量不完整或是 symlink 的目錄會印 WARN。
判斷是掃描當下的狀態；要刪時用依據欄寫的指令，它刪之前會重查一次。

| 判斷 | 意思 |
|---|---|
| 可刪 | 刪掉只需重新下載或重建，或所屬 session 已結束。依據欄寫的指令會刪它；擁有者 app 還在跑時，那個指令會跳過 |
| 保留 | 還在用 |
| 自行確認 | script 判斷不了，依據欄寫原因 |

| 種類 | 怎麼判斷 |
|---|---|
| Claude scratchpad | 和 basic 同一套規則：session 已結束、閒置超過 `CLAUDE_TMP_DAYS` 天才是可刪 |
| Gradle 快取 | 都是可刪，會重新下載或重建。`--caches` 一次清整個 `caches`，不分版本 |
| Android 系統映像 | 和 `--simulators` 同一套規則：不是最新版、也沒有 AVD 在用才是可刪 |
| Gradle 發行版、Android NDK | 在 `CLEAN_PROJECT_DIRS` 的專案設定檔裡找版本號，找到就保留並列出檔案；找不到是自行確認，因為專案可能用工具的預設版本。script 不清這兩種 |

## 用法

以下指令在 `mac/` 目錄執行（在 repo 根目錄就把 `./clean-dev-mac.sh` 換成 `./mac/clean-dev-mac.sh`）：

```bash
./clean-dev-mac.sh                     # basic，只報告
./clean-dev-mac.sh --caches            # 只有 caches，只報告
./clean-dev-mac.sh --preset standard   # basic＋caches，只報告
./clean-dev-mac.sh --projects ~/Projects --stale-days 60   # 只有 projects，只報告
./clean-dev-mac.sh --simulators --keep-simulator "iPhone 17e"   # 只有 simulators，保留一台，只報告
./clean-dev-mac.sh --apply             # 實際清 basic
./clean-dev-mac.sh --apply --preset standard --projects "$HOME/Projects:$HOME/work"
```

| 旗標 | 作用 |
|---|---|
| `--apply` | 真的刪除；沒有這個旗標時只報告 |
| `--basic` | 清 basic。沒有指定任何類別或組合時的預設 |
| `--caches` | 清 caches |
| `--simulators` | 清 simulators：所有 iOS 模擬器與 Android AVD（含裡面的 app 與資料）、無法使用或已過時的模擬器 runtime、舊版 Android system-images |
| `--keep-simulator NAME` | 搭配 `--simulators` 或 `--preset full`，保留這一台；可重複指定，見[挑要保留的模擬器](#挑要保留的模擬器) |
| `--projects [DIR]` | 清 projects；可重複指定，或用冒號分隔多個目錄。不帶 DIR 時用 `CLEAN_PROJECT_DIRS`，沒設、或 DIR 是空字串就以 exit code 2 結束；有任何一個 `--projects DIR` 時只掃指定的。DIR 不做 glob 展開；`~`、`/`、`~` 的上層目錄與 `~/Library` 底下會被拒絕（見 projects 類） |
| `--preset NAME` | 固定的組合，見[組合](#組合)；可以再疊加上面的旗標 |
| `--stale-days N` | projects 的門檻天數（預設 30，最小 1）；天數語意見[天數怎麼算](#天數怎麼算) |
| `--large-dev` | 單獨執行，只列不刪，見[找出大型開發目錄](#找出大型開發目錄) |
| `--output FILE` | 搭配 `--large-dev`，把全部結果另存成 TSV |
| `-h`, `--help` | 顯示說明 |

舊旗標 `--include-caches`、`--include-simulators`、`--include-projects` 會以 exit code 2 結束並印出新寫法：
舊的會連 basic 一起清，新的只清指定的類別，所以不默默當成同一件事。

未知參數、`--stale-days` 或 `KEEP_LOGS_DAYS` 不是 1 以上的整數、`HOME` 是空的／`/`／不存在的目錄時，
以 exit code 2 結束，什麼都不刪。任何一項清除失敗（包括「只刪超過 N 天的項目」這類部分清除）或
`--projects` 指到被拒絕的目錄、`--keep-simulator` 的名稱找不到，會記 ERROR 並繼續跑其他項目，最後以 exit code 1 結束。

| 環境變數 | 預設 | 作用 |
|---|---|---|
| `LOG_DIR` | `~/logs/clean-dev-mac` | log 目錄，裡面的 `clean-dev-mac-*.log` 超過 `KEEP_LOGS_DAYS` 天會在 `--apply` 時刪除；dry-run 只報告數量 |
| `KEEP_LOGS_DAYS` | 30 | log 保留天數，最小 1 |
| `CODE_SIGN_CLONE_BASE` | `$(dirname $(getconf DARWIN_USER_TEMP_DIR))/X` | Chrome／Edge code_sign_clone 的上層目錄 |
| `CLAUDE_TMP_DIR` | `/private/tmp/claude-<UID>` | Claude Code 暫存目錄 |
| `CLAUDE_TMP_DAYS` | 1 | 已結束的 Claude Code session 的 scratchpad 閒置超過幾天才清，範圍 1–99999；還開著的不論多久都不清 |
| `CLEAN_PROJECT_DIRS` | 未設 | 放專案的目錄，冒號分隔多個；加 `--projects`（不帶目錄）或 `--preset full` 才會掃，單獨設定不會多清東西。`--large-dev` 也用它找專案用到的 Gradle 與 NDK 版本。拒絕規則與 `--projects` 相同 |
| `DISABLE_TOOL_COMMANDS` | false | 設為 `true` 時不執行 simctl、brew、npm、pnpm、go、dotnet、`dart pub cache gc` 等外部指令（連 `pnpm store path`、`go env`、`simctl list devices` 這種只查詢的也不跑），log 記「略過（DISABLE_TOOL_COMMANDS）」；`--simulators` 的 iOS 模擬器與 runtime 整項略過（不改成直接刪目錄）；pub cache 改走路徑清理，log 記「DISABLE_TOOL_COMMANDS=true，不執行 dart pub cache gc，改用路徑清理」；找 Flutter SDK 時也只認 `FLUTTER_ROOT`，不看 PATH 與預設安裝位置 |
| `FLUTTER_ROOT` | 未設 | Flutter SDK 根目錄，`--caches` 會清它的 `bin/cache`。沒設時依序找 PATH 上的 `flutter`、`~/development/flutter`、`~/flutter`、`~/sdk/flutter`、`/opt/flutter`。有設就只用它，驗證不過就不清、也不改找別的位置 |
| `PUB_CACHE` | `~/.pub-cache` | pub cache 位置；要通過驗證才清（見 caches 類說明） |

輸出開頭與結尾都會印 `df -h /` 的可用空間，最後印「可釋放」（dry-run）或「已釋放」（`--apply`）總量。
dry-run 的總量是估計值：caches 用官方指令清的項目以目前目錄大小計，是上限（例如 `pnpm store prune`
只刪沒被引用的套件）；Homebrew 的量另外印出，不計入總量；模擬器 runtime 大小由 simctl 決定，也不計入；
code_sign_clone 與瀏覽器本體共用空間，`du` 量到的大小不是實際占用，所以不印大小，也不計入。

## 四個類別

指定哪一類就只清哪一類，可以疊加；都沒指定時只清 basic。

### 組合

| `--preset` | 清哪些類別 | 適合 |
|---|---|---|
| `light` | basic | 排程，和不加旗標相同 |
| `standard` | basic、caches | 平常清理 |
| `full` | basic、caches、projects、simulators | 想清到最乾淨。**會刪掉所有模擬器**（可用 `--keep-simulator` 保留）；沒設 `CLEAN_PROJECT_DIRS`、也沒帶 `--projects DIR` 時，projects 略過 |

常用的其他組合直接疊旗標，寫成 shell alias 即可。

### basic：`--basic`，沒有副作用或只是重建成本

| 項目 | 路徑 | 做法 | 擁有者 app |
|---|---|---|---|
| Chrome code_sign_clone | `$CODE_SIGN_CLONE_BASE/com.google.Chrome.code_sign_clone` | 清空內容 | Google Chrome |
| Edge code_sign_clone | `$CODE_SIGN_CLONE_BASE/com.microsoft.edgemac.code_sign_clone` | 清空內容 | Microsoft Edge |
| Xcode DerivedData | `~/Library/Developer/Xcode/DerivedData` | 清空內容 | Xcode、xcodebuild |
| Xcode Products | `~/Library/Developer/Xcode/Products` | 整個刪除 | Xcode、xcodebuild |
| Xcode 應用程式快取 | `~/Library/Caches/com.apple.dt.Xcode` | 整個刪除 | Xcode、xcodebuild |
| 失效的模擬器 | — | `xcrun simctl delete unavailable` | Xcode、Simulator |
| CoreSimulator logs | `~/Library/Logs/CoreSimulator` | 清空內容 | Xcode、Simulator |
| Codex CLI 舊版本 | `~/.codex/packages/standalone/releases/*` | 保留 `current` 指到的版本與最新的穩定版（完全沒有穩定版時保留最新的預發行版）；無法辨識的名稱一律保留，其餘刪除 | — |
| Claude Code scratchpad | `$CLAUDE_TMP_DIR/s/<編號>` | session 已結束、閒置超過 `CLAUDE_TMP_DAYS` 天（預設 1）的刪除（見表下說明） | 還開著的 session、正在用裡面檔案的程式 |
| Claude Code 其他暫存 | `$CLAUDE_TMP_DIR/<專案>/<session>` | 每個專案目錄下閒置超過 7 天的刪除；還開著的 session 保留（見表下說明） | 同上 |
| Homebrew | — | `brew cleanup --prune=all`（dry-run 用 `-n`） | — |
| Codex runtime 安裝暫存 | `~/.cache/codex-runtimes/codex-runtime-install-*` | 超過 1 天的才刪 | — |
| CoreSimulator 快取 | `~/Library/Developer/CoreSimulator/Caches` | 清空內容（dyld shared cache 等，會重建） | Xcode、Simulator、開機中的模擬器、xcodebuild |
| XCTestDevices | `~/Library/Developer/XCTestDevices` | 清空內容（平行測試複製出來的模擬器） | Xcode、Simulator、開機中的模擬器、xcodebuild |
| Interface Builder 快取 | `~/Library/Developer/Xcode/UserData/IB Support` | 整個刪除 | Xcode |
| 開發工具 log | `~/Library/Logs/JetBrains`、`~/.config/gcloud/logs`、`~/.azure/logs` | 清空內容（只動 log 目錄，設定與憑證不碰） | — |
| Android 模擬器（AVD） | `~/.android/avd/*.avd` | **只報告**每台的大小，不清；有 `--simulators` 時改由 simulators 處理，這裡不報告 | — |
| Claude Code 對話紀錄 | `~/.claude/projects` | **只報告**大小，不清 | — |
| Codex 對話紀錄 | `~/.codex/sessions` | **只報告**大小，不清 | — |

- **code_sign_clone** 是 Chrome 更新時為了驗章複製出來的整份 app，照理說用完會刪，實際上會殘留。
  這些副本是 APFS clone（只記錄內容與原檔相同，不另外占空間），`du` 卻每份都算一次：實測一台機器累積 173 份，
  `du` 報 254 GiB，獨占的空間是 0。副本的版本和目前安裝的不同時才可能真的占空間，所以仍然會清。瀏覽器開著時裡面可能有正在使用的那份，所以瀏覽器在跑就跳過；
  要清就先完全結束 Chrome（⌘Q）。
- **Codex CLI**：`current` symlink 解析不到時整項跳過，不刪任何版本。目錄名稱像
  `0.156.0-aarch64-apple-darwin`，先去掉 `-<arch>-apple-darwin` 平台後綴（沒有後綴的也可以）。剩下的字串**整串**比對，不是只看開頭：
  整串是數字版本（`^[0-9]+(\.[0-9]+)*$`，例如 `0.10.0`）就是穩定版；整串是數字版本接 `-alpha`、`-beta`、`-rc`、
  `-pre`、`-dev`，後面只再接可有可無的數字段（`^[0-9]+(\.[0-9]+)*-(alpha|beta|rc|pre|dev)(\.?[0-9]+)*$`，例如
  `0.10.0-alpha.1`、`0.3.0-rc1`、`0.3.0-beta`）是預發行版；其他名稱（例如 `0.3.0-linux`、`0.3.0-devbuild`、
  `0.3.0-alpha.1-linux`）一律保留，
  並記「無法辨識版本名稱，保留」，也不參與「最新」的判斷。「最新」取最新的穩定版；完全沒有穩定版時才取最新的
  預發行版（去掉平台後綴後以 `sort -V` 比較，所以不同架構的名稱也能互相比較）。
  `current` 永遠保留，所以 `current` 是預發行版時，它和最新的穩定版都會留下。
- **Claude Code scratchpad** 是各 session 放測試副本、clone 與建置產物的地方，session 結束後不會自己刪；
  實測一台機器 4 天累積 44 GB。判斷方式：
  - 還開著的 session 看 `~/.claude/sessions/*.json`（設了 `CLAUDE_CONFIG_DIR` 就看那裡）裡 process 還在的那些，
    它的 scratchpad 編號從該 session 的對話紀錄（`scratchpadDirectory`）查。
  - 有開著的 session 查不到對照、登記檔讀不懂或沒有 `sessions` 目錄時，`s/` 整項略過並印出原因。
    剛開、還沒送過訊息的 session 就會這樣，送一則訊息或關掉它再跑。
  - 查不到所屬 session 的 scratchpad 一律保留，並印出份數：可能是用另一個 `CLAUDE_CONFIG_DIR` 開的 session，
    也可能是對話紀錄已過保留天數被 Claude Code 清掉。確定不要的手動刪。
  - 每一份刪除前會先改名成 `s/.cleaning-<編號>` 再重查一次；途中 session 又開了、或變得無法確認，就改回原名保留；
    原名已被重新建立時不覆蓋，舊內容留在 `.cleaning-<編號>` 並印出位置。
    最後一步是讀登記檔，接著立刻刪；從那時起才 resume 的那一份擋不住，內容會不見：跑 `--apply` 時別 resume 閒置超過期限的 session。
    中斷留下的 `.cleaning-*` 下次執行時照同樣的規則處理；要保留的會還原名稱，內容可能不完整
    （執行途中才 resume 的，可能要再下一次執行才還原，或還原時沒有提醒）。
  - 只看得到一個設定目錄登記的 session。同時用多個 `CLAUDE_CONFIG_DIR`、又把它們的 `projects` 連到同一處時，
    另一個設定目錄開著的 session 會被當成已結束：先關掉它們再跑。
  - 「閒置」看目錄裡所有檔案的 mtime，任何一個在期限內改過就保留；對裡面的 clone 跑 `git status` 也會更新 `.git/index`。
  - 交接筆記若引用已結束 session 的 scratchpad，超過天數一樣會刪：要留的檔案先搬出來。
  - dry-run 與 `--apply` 都會印出 scratchpad 保留幾份、各因為什麼。
- **Claude Code 其他暫存**的第一層是專案目錄、第二層才是各 session，script 不直接刪整個專案目錄。
  還開著的 session 同樣看登記檔：登記檔讀不到或讀不懂時整項略過；沒有 `sessions` 目錄時沒有登記可看，只依 7 天與有沒有程式在用判斷。
  這裡不檢查所屬：用另一個 `CLAUDE_CONFIG_DIR` 開著、閒置超過 7 天的 session，工具輸出會被刪。
- `CLAUDE_TMP_DIR` 是 `~` 或 `~` 的上層時，兩種暫存都拒絕清理並以錯誤結束。
- **只報告的三項**清了會掉資料或要改設定，所以只印大小：AVD 要縮小用 Android Studio Device Manager 的
  「Wipe Data」（模擬器內資料會消失），整個不要了用 `--simulators` 清；Claude Code 對話紀錄由 `~/.claude/settings.json` 的 `cleanupPeriodDays`
  控制保留天數（預設 30）；Codex 對話紀錄依年／月分目錄，要清就手動刪舊的。
  細節見 [disk-space-knowledge.md 的〈AI 工具〉](disk-space-knowledge.md#ai-工具)。

### caches：`--caches`，清了會重新下載

npm、pnpm、Go、.NET 用官方指令；pub cache 有 `dart` 時用官方的 `dart pub cache gc`；其餘直接刪路徑
（理由見表下說明）。同一個路徑只清一次。

| 項目 | 做法 | 量測路徑 | 擁有者 app |
|---|---|---|---|
| npm | `npm cache clean --force`；`~/.npm` 有不屬於你的檔案時先印 WARN 與 chown 提示（見表下說明） | `~/.npm/_cacache` | — |
| pnpm | `pnpm store prune` | `pnpm store path` 的結果 | — |
| npm log | 刪除 `~/.npm/_logs` | 同左 | — |
| Yarn | 刪除 `~/Library/Caches/Yarn`（v1）與 `~/.yarn/berry/cache`（Berry） | 同左 | — |
| Bun | 刪除 `~/.bun/install/cache` | 同左 | — |
| Go | `go clean -cache`、`go clean -modcache` | `go env GOCACHE`、`go env GOMODCACHE` | — |
| .NET | `dotnet nuget locals all --clear` | `~/.nuget/packages` | — |
| Gradle | 刪除 `~/.gradle/caches`、`daemon`、`.tmp`（保留 `wrapper` 與 `gradle.properties`） | 同左 | Android Studio、IntelliJ IDEA、Gradle daemon、Kotlin compile daemon、Android emulator |
| CocoaPods | 刪除 `~/Library/Caches/CocoaPods` | 同左 | — |
| SwiftPM | 刪除 `~/Library/Caches/org.swift.swiftpm` | 同左 | Xcode、xcodebuild |
| Dart analysis server | 刪除 `~/.dartServer` | 同左 | — |
| pub cache | 有 `dart` 且沒設 `DISABLE_TOOL_COMMANDS=true`：`PUB_CACHE=<路徑> dart pub cache gc --force`，再刪 `.tmp`、`_temp`。否則刪除 `hosted`、`hosted-hashes`、`git`、`.tmp`、`_temp`。路徑是 `$PUB_CACHE`（預設 `~/.pub-cache`），兩種做法都保留 `bin` 與 `global_packages`；要先通過驗證 | 整個 pub cache 目錄（gc）；各路徑（路徑清理） | flutter 指令、Dart analysis server |
| Flutter SDK artifacts | 刪除 `$FLUTTER_ROOT/bin/cache`；要先通過驗證 | 同左 | flutter 指令、Dart analysis server |
| iOS DeviceSupport | 刪除 `~/Library/Developer/Xcode/iOS DeviceSupport` 下超過 90 天的項目 | 同左 | Xcode |
| watchOS DeviceSupport | 刪除 `~/Library/Developer/Xcode/watchOS DeviceSupport` 下超過 90 天的項目 | 同左 | Xcode |
| Chrome 快取 | 清空 `~/Library/Caches/Google/Chrome` | 同左 | Google Chrome |
| Edge 快取 | 清空 `~/Library/Caches/Microsoft Edge` | 同左 | Microsoft Edge |
| Cursor 快取 | 清空 `~/Library/Caches/Cursor` | 同左 | Cursor |
| Kotlin/Native 舊版本 | `~/.konan/kotlin-native-prebuilt-*` 每組只保留版本最新的一個，其餘刪除（見表下說明） | 各版本目錄 | Android Studio、Gradle daemon、Kotlin compile daemon、IntelliJ IDEA |
| Kotlin LSP workspace 索引 | 刪除 `~/Library/Caches/JetBrains/IntelliJServer/workspaces` 下整個目錄超過 14 天沒有更新的項目 | 同左 | Kotlin LSP |
| Robolectric android-all | 刪除 `~/.m2/repository/org/robolectric` 下的 `android-all` 與 `android-all-instrumented`（見表下說明） | 各 artifact 目錄 | Android Studio、Gradle daemon、IntelliJ IDEA |
| Playwright | **只報告**，不清 | `~/Library/Caches/ms-playwright*` | — |
| 其他開發工具快取 | 刪除下方清單的路徑（都在 `~` 底下） | 同左 | — |
| Android SDK／build 快取 | 刪除 `~/.android/cache`、`~/.android/build-cache` | 同左 | Android Studio、IntelliJ IDEA、Gradle daemon、Kotlin compile daemon、Android emulator |
| Android Studio 快取 | `~/Library/Caches/Google/AndroidStudio*` 的每一個版本（含舊版本），清空其中的 `caches`、`index`、`tmp`；不整個刪舊版本目錄，因為同層的 `LocalHistory` 是 IDE 的本機修改歷史（含未 commit 的改動），無法重建 | 各版本目錄 | Android Studio |
| SwiftPM 全域快取 | 刪除 `~/.cache/swift-package-manager` | 同左 | Xcode、xcodebuild |
| macOS／tvOS／visionOS／xrOS DeviceSupport | 刪除 `~/Library/Developer/Xcode/<平台> DeviceSupport` 下超過 90 天的項目 | 同左 | Xcode |

- **其他開發工具快取**：從 [Mole](https://github.com/tw93/mole) 的 `lib/clean/dev.sh` 挑出開發機用得到、
  內容只有下載或建置快取的路徑，直接刪路徑（理由同 Yarn：不依賴工具版本）：

  | 類別 | 路徑 |
  |---|---|
  | Node／前端 | `.cache/node/corepack`、`.cache/node-gyp`、`.node-gyp`、`.cache/typescript`、`.cache/electron`、`.turbo/cache`、`.vite/cache`、`.cache/vite`、`.cache/webpack`、`.parcel-cache`、`.cache/eslint`、`.cache/prettier` |
  | Python | `Library/Caches/pip`、`.pyenv/cache`、`.cache/poetry`、`Library/Caches/pypoetry/artifacts`、`Library/Caches/pypoetry/cache`、`.cache/ruff`、`.cache/mypy`、`.pytest_cache` |
  | Ruby | `.rbenv/cache`、`.gem/specs`、`.bundle/cache` |
  | Rust | `.rustup/downloads`（toolchains 不碰） |
  | Expo | `.expo/` 底下的 `expo-go`、`android-apk-cache`、`ios-simulator-app-cache`、`native-modules-cache`、`schema-cache`、`template-cache`、`versions-cache`（`state.json` 有登入資訊，不碰） |
  | 其他 | `.kube/cache/discovery`、`.kube/cache/http`（`.kube/cache` 底下其他目錄可能是 kubelogin 等 credential plugin 的 token，不碰）、`.cache/pre-commit` |
- **npm**：以前用 `sudo npm`（例如 `sudo npm install -g`）裝過東西時，npm 會以 root 身分把檔案寫進
  `~/.npm`，之後 `npm cache clean --force` 刪到它們就失敗（`EACCES`，npm 自己也會提示 cache 裡有
  root-owned files），其餘檔案照樣刪掉。script 清 npm 前先找 `~/.npm` 底下第一個不屬於你的項目
  （找到一個就停，`DISABLE_TOOL_COMMANDS=true` 時也照樣找），找到就記 WARN，附上那個路徑與可直接複製、
  已展開 uid:gid 的修正指令（例如 `sudo chown -R 501:20 ~/.npm`），`npm cache clean --force` 照樣執行，
  失敗時沿用一般的 ERROR 與 exit 1。script 本身不呼叫 `sudo`，chown 要自己跑。
  預防：全域套件不要用 `sudo` 安裝；node 裝在家目錄（mise、nvm 這類版本管理工具）就不需要 `sudo`。
- **pub cache** 有兩種做法：
  - 有 `dart` 且沒設 `DISABLE_TOOL_COMMANDS=true` 時跑 `dart pub cache gc --force`。它只刪沒被任何
    active root（`~/.pub-cache/active_roots` 記的、跑過 `pub get` 的專案與 `pub global` 工具）引用的套件，
    作用中專案的依賴不必重新下載。`--force` 跳過確認提示；不加 `--collect-recent` 時，最近才加入的
    檔案不會被刪。這條路徑不清 `hosted-hashes`：gc 會自己刪掉被刪套件的 hash，但保留下來的套件少了
    hash，下次 `pub get` 會整包重新下載（`pub get -v` 印出 `has no content-hash - redownloading`）。
  - 否則退回路徑清理：刪 `hosted`、`git`，`hosted-hashes`（已下載 archive 的 hash）隨 `hosted` 一起失效，
    一起刪；清掉後每個 Flutter 專案下次都要 `flutter pub get`。
  - 兩種做法都清 `.tmp`（舊版 pub 暫存）與 `_temp`（新版 pub 的下載暫存）。
  - 不用 dart 官方的 cache clean 子指令，因為它會清整個 `PUB_CACHE`，連 `dart pub global activate`
    裝的工具（melos、fvm 等）一起刪掉；兩種做法都保留 `bin` 與 `global_packages`，這些工具清完仍可用。
  清之前先驗證：路徑不是 `/`、`~` 或 `~` 的上層目錄，而且底下有 `hosted` 或 `global_packages` 其中之一；
  不符合就記 WARN 不清。不看目錄名稱（預設路徑一定叫 `.pub-cache`，明確設定的 `PUB_CACHE` 可以是任何名字，
  名稱擋不到東西），也不把 `bin` 當標記（`~/bin` 很常見，擋不住 `PUB_CACHE=$HOME`）。
- **Gradle** 只清 `caches`、`daemon`、`.tmp`。`wrapper` 是各版 Gradle 本體，`gradle.properties` 常含
  signing 設定，兩者都保留。
- **Yarn** 直接刪路徑，不跑 `yarn cache clean`：`yarn` 實際跑的是 v1 還是 Berry 取決於 corepack 與所在目錄，
  兩版的 `yarn cache clean` 清的位置不同；刪路徑則兩版都涵蓋，也不會同一份快取清兩次。
- **Flutter SDK artifacts** 清掉後，下次執行 `flutter` 會自動重新下載（precache）。SDK 位置依序看
  `FLUTTER_ROOT`、PATH 上的 `flutter`、預設安裝位置；`DISABLE_TOOL_COMMANDS=true` 時只認明確設定的
  `FLUTTER_ROOT`，沒設就跳過。這是為了沙盒測試：假 HOME 擋不住 PATH，若照常從 PATH 找，會找到真實機器上的
  SDK 並把它的 `bin/cache` 刪掉。
  不論 SDK 位置從哪來，都要有 `bin/flutter` 與 `bin/internal`、而且不是 `/`、`~` 或 `~` 的上層目錄，
  才算 Flutter SDK；例如 `FLUTTER_ROOT=$HOME` 時 `~/bin/cache` 不會被刪。明確設定的 `FLUTTER_ROOT`
  驗證不過會記 WARN；自動偵測的候選驗證不過就換下一個。
- **Kotlin/Native** 的「每組只保留最新版」：目錄名稱結尾要是純數字版本（`1.9.23`、
  `2.0.0`），版本號前面的部分是組名，所以 `kotlin-native-prebuilt-macos-aarch64-` 與 `-x86_64-`
  各自保留一個。組內以 `sort -V` 比較（`1.10.1` 比 `1.9.23` 新）。
  結尾不是純數字版本的名稱（`2.1.0-RC`、`.konan/dependencies`），以及組名裡還有 `N.N` 的預發行版
  （`2.1.0-RC1`、`2.0.20-Beta2`、`2.2.0-dev-1234`，結尾的數字不是版本）一律保留並記「無法辨識版本」。
  專案若釘在被刪的舊版 Kotlin，下次 build 會重新下載該版（每版約 1 GB）。
- **Kotlin LSP workspace 索引**是 `kotlin-lsp` 為每個開過的專案建的索引（每份約 200 MB），判斷依據是
  目錄裡所有檔案與子目錄的 mtime：任何一個在 14 天內改過就保留（LSP 只改深層的檔案，第一層目錄的 mtime
  不會跟著變）；LSP 在跑時整項跳過。刪掉的專案下次打開會重建索引。
- **Robolectric android-all** 是 Robolectric 依測試的 Android SDK 版本下載的 Android framework jar
  （`android-all-instrumented` 或 `android-all`，依 Robolectric 版本而定；每個 SDK 版本約 100–200 MB），
  下次跑 Robolectric 測試時重新下載，每個 SDK 版本都刪。設了 `robolectric.offline=true`、
  jar 是手動放進來的環境，清掉後測試跑不起來，不要對它跑 `--caches`。用 `mvn test` 跑 Robolectric 時沒有對應的擁有者，
  清之前先確認沒有 Maven 測試在跑。只刪這兩個 artifact；`~/.m2/repository` 的其他套件可能是
  `mvn install`／`publishToMavenLocal` 裝進來、只存在本機的套件，不碰。
- **Playwright** 只列出各目錄大小，以及同一瀏覽器有多個 revision 時較舊的那幾個。
  Playwright 有自己的 revision 對應規則，砍錯會讓測試報錯（`Executable doesn't exist …`），要重跑
  `npx playwright install` 才能恢復，所以留給人手動處理，
  步驟見 [disk-space-knowledge.md 的 Playwright 一節](disk-space-knowledge.md#playwright)。

### projects：`--projects [DIR]`，專案內久未動過的產物

每個人放專案的位置不同，script 沒有預設目錄。只跑一次就用 `--projects DIR`；固定的位置寫進 `~/.zshrc`，之後加
不帶目錄的 `--projects` 就好：

```bash
export CLEAN_PROJECT_DIRS="$HOME/work:$HOME/side-projects"   # 換成你的目錄
./clean-dev-mac.sh --projects
```

launchd 與 cron 不讀 `~/.zshrc`，排程要用時把變數寫進排程設定，或直接用 `--projects DIR`。

在每個 DIR 底下用 `find -maxdepth 4` 找專案，並跳過（prune）DIR 底下所有隱藏目錄（`.git`、`.cursor`、
`.npm` 等以 `.` 開頭的）以及 `node_modules`、`build`、`Pods`，避免往深處爬、也避免把編輯器外掛或 npx 快取
裡的 `node_modules` 當成專案產物。DIR 本身是隱藏目錄時照樣掃，只是不進它底下的隱藏目錄。

DIR 是 `/`、`~`、`~` 的上層目錄（例如 `/Users`），或在 `~/Library` 底下時，拒絕掃描這個 DIR：記 ERROR
並提示改指定實際放專案的資料夾，其他類別與其他 DIR 照跑，最後 exit code 1。比對時會先正規化
（去掉結尾 `/`、`//`、`/.`，並解析 symlink）。`--projects` 的參數不做 glob 展開，`"~/p*"` 會被當成字面上的
目錄名稱。

| 找到 | 清什麼 | 什麼時候清 |
|---|---|---|
| `pubspec.yaml` | 同層的 `build/` 與 `.dart_tool` | 分開判斷，條件相同：目錄本身的 mtime 超過 `--stale-days` 天，且裡面沒有任何項目在 `--stale-days` 天內更新（pub get、flutter run、重新 build 只改深層檔案，目錄本身的 mtime 不會跟著變） |
| `package.json` | 同層的 `node_modules` | `node_modules/.package-lock.json`（沒有就看 `node_modules` 本身）的 mtime 超過 `--stale-days` 天 |

報告逐項列出路徑和大小。清掉的代價是下次打開那個專案要重新 `flutter build`／`npm install`；
`.dart_tool` 清掉後 `flutter run`／`flutter pub get` 會重建。`.dart_tool` 是直接檢查專案目錄下的這個名稱，
不違反「不進隱藏目錄」：掃描時仍不往隱藏目錄裡找專案。

### simulators：`--simulators`，模擬器（含裡面的 app 與資料）、runtime 與舊系統映像

測試用的模擬器全部刪掉，要用時再建；想留幾台就用 `--keep-simulator` 指定。清掉的是模擬器本身與裡面的 app、登入狀態、測試資料，
所以要明確指定，不包含在 `light`、`standard` 裡。

| 項目 | 做法 | 擁有者 app |
|---|---|---|
| 所有 iOS 模擬器 | `xcrun simctl delete all`（量測 `~/Library/Developer/CoreSimulator/Devices`） | Xcode、Simulator、開機中的模擬器、xcodebuild |
| 無法使用的模擬器 runtime | `xcrun simctl runtime delete --unusable` | Xcode、Simulator、開機中的模擬器、xcodebuild |
| 已有更新版本的模擬器 runtime | `xcrun simctl runtime delete --outdated`（同一個 runtime 識別碼已有更新版本的舊版） | Xcode、Simulator、開機中的模擬器、xcodebuild |
| 所有 Android AVD | 清空 `~/.android/avd`（每台的 `.avd` 目錄與 `.ini`，含快照） | Android Studio、Android emulator |
| Android system-images 舊版本 | `~/Library/Android/sdk/system-images` 每種只保留版本最新的一個與 AVD 在用的，其餘刪除（見下方說明） | Android Studio、Android emulator、Gradle daemon |

- iOS 三項由 simctl 執行，不直接刪 `CoreSimulator/Devices` 目錄：模擬器狀態由 CoreSimulator 管，
  直接刪會讓它的裝置清單與目錄對不上。先跑 `xcrun simctl list devices`，有 `(Booted)`、`(Booting)`、`(Shutting Down)` 的模擬器
  （例如背景的 `xcodebuild test`）或這個查詢失敗時整項跳過，不關機、不刪。執行前也檢查開機中的模擬器（`launchd_sim`）與
  `xcodebuild` 的 process：平行測試的 clone 在 XCTestDevices 底下，不會出現在 `simctl list devices`，靠這個擋。
- 沒有符合條件的 runtime 時 simctl 會以 exit code 2 結束並印 `No matching images found to delete`，script 記成
  SKIP，不算失敗。其他失敗記 ERROR，最後 exit code 1。
- 仍可使用、也沒有更新版本的 runtime 不刪：要測哪些 iOS 版本由人決定，手動步驟見
  [disk-space-knowledge.md 的 Xcode／iOS 一節](disk-space-knowledge.md#xcodeios)。
- **Android system-images** 依種類（`<tag>/<abi>`，例如 `google_apis/arm64-v8a`）分組，每組只保留版本最新的一個。
  下列一律保留：有 AVD 在用的（看每個 AVD `config.ini` 的 `image.sysdir.1`，含 Gradle managed device 與 `.ini` 指到別處的 AVD）、
  名稱不是純數字版本的（`android-37.2-beta3`）、沒有 `system.img` 的（安裝不完整，也不算最新版）。
  AVD 從 `~/.android/avd` 與 `ANDROID_AVD_HOME`、`ANDROID_USER_HOME`、`ANDROID_EMULATOR_HOME`、`ANDROID_SDK_HOME`、
  `ANDROID_PREFS_ROOT` 指到的位置找；這些位置讀不到（例如外接碟沒掛載），或任何一個 AVD 讀不出用哪個映像，就整項略過。
  專案的測試腳本若指定舊版，下次跑會重新下載該版（下載約 1.5 GB，解開後 2–8 GB）。
  system-images 先於 AVD 處理，「在用」以刪除之前的 AVD 為準：同一次被刪的 AVD 用的舊映像會留到下一次執行才刪，
  這樣預覽列的和實際刪的一致。要保留的其餘映像用 `sdkmanager --uninstall` 手動移除，步驟見 [disk-space-knowledge.md 的 Android 一節](disk-space-knowledge.md#android)。
- 刪掉後要在 Xcode「Devices and Simulators」或 Android Studio Device Manager 重建模擬器。

#### 挑要保留的模擬器

```bash
./clean-dev-mac.sh --simulators                      # 先看每一台的名稱
./clean-dev-mac.sh --simulators --keep-simulator "iPhone 17e" --keep-simulator Pixel_9
```

- 名稱是 iOS 模擬器的名稱或 UDID，或 AVD 名稱（`emulator -list-avds` 印的那個，不是 Device Manager 顯示的標題）。
  要完全相符，大小寫也算；同名的 iOS 模擬器全部保留，只留其中一台就用 UDID。
- 任何一個名稱找不到，記 ERROR 並列出目前有的名稱，模擬器這一類整個不清（包括 runtime 與系統映像），其他類別照跑：
  打錯字時照刪，會刪到你要留的那一台。列不出 iOS 模擬器時（`simctl` 失敗）iOS 的名稱也算找不到。
- 沒有要保留的 iOS 模擬器用 UDID 逐台 `simctl delete`，不用 `delete all`。這時 basic 也不跑
  `simctl delete unavailable`，因為要保留的可能正是失效的那一台。
- 保留只對這一次有效：下次沒帶 `--keep-simulator` 就不算數，失效的 iOS 模擬器也會被 basic 清掉。
- 帶了 `--keep-simulator` 時，`~/.android/avd` 第一層的 AVD 要全部都是標準格式才會刪。標準格式是：
  `<名稱>.avd` 與 `<名稱>.ini` 成對，`.avd` 裡有 `config.ini`，`.ini` 的 `path=` 就是那個 `.avd`，而且沒有 `avdmanager` 不會寫的內容。
- 有一台不是（搬到外接碟、改過家目錄名稱、手動改過 `.ini`、上次只刪掉一部分），這次就不刪任何 AVD，記 WARN 並列出是哪一台。
  修好或移走那一台再跑；不要改成不帶 `--keep-simulator`，那會連要保留的一起刪。
- `gradle-managed` 這類其他目錄，帶了 `--keep-simulator` 就不動。

## 安全檢查

- **HOME**：`HOME` 是空的、`/`、正規化後是 `/`（例如 `//`），或不是存在的目錄時，開頭就以 exit code 2 結束，
  不建立 log、不刪任何東西。
- **危險路徑**：每個要刪的路徑先正規化（去掉結尾 `/`、`//`、`/.`；目錄存在時也比對解析 symlink 後的實體路徑），
  是 `/`、`~` 或 `~` 的上層目錄就記 ERROR 不刪。
- **symlink**：要清的路徑本身是 symlink 時一律略過並記「是 symlink，為安全起見略過」，不跟進去清，
  也不刪 symlink 本身。
- **中間層 symlink**：要清的路徑在 `~` 底下、`~` 與它之間任何一層是 symlink（例如 `~/.kube` 或 `~/.cache`
  指到外接碟）時也略過，記「路徑中間有 symlink（那一層），為安全起見略過」，不跟著刪到 symlink 指的地方。
  `~` 本身是 symlink 不算。通過檢查的根目錄從根目錄往下查：pub cache（`PUB_CACHE` 或預設的 `~/.pub-cache`）、
  Flutter SDK（`FLUTTER_ROOT` 或自動偵測到的 SDK）、`--projects` 的目錄；根目錄本身或它上面經過 symlink 不算中間層，
  根目錄底下有 symlink 照樣略過。不在 `~` 底下的路徑（例如 Claude Code 暫存）不做這項檢查。
- **部分清除失敗**：「只刪超過 N 天的項目」這類清除，刪除指令失敗或刪完後仍有符合條件的項目，會記 ERROR。

### 天數怎麼算

所有「超過 N 天」都是指 mtime 早於「執行當下往前 N×24 小時」，用 `find -mmin +(N×1440)` 判斷。
不用 `find -mtime +N`：實測 macOS 的 `-mtime +N` 要超過 N+1 天才命中（`-mtime +1` 要超過 48 小時才命中），比字面多一天。
適用於 `--stale-days`（最小 1）、`KEEP_LOGS_DAYS`（最小 1）、Claude Code scratchpad 的 `CLAUDE_TMP_DAYS`（1–99999）、Claude Code 其他暫存的 7 天、Codex runtime 安裝暫存的
1 天、Kotlin LSP workspace 索引的 14 天、各平台 DeviceSupport 的 90 天。例如 `--stale-days 1` 時，25 小時前的 `build/` 會清、
23 小時前的不會。

## 擁有者 app 跳過機制

每個項目宣告自己的擁有者，只要其中一個在跑就跳過這一項，繼續下一項，不等待。
dry-run 也照樣判斷，會印出「會跳過 X：Y 正在執行」並附上目前大小。

| 擁有者 | 判斷方式 | 影響的項目 |
|---|---|---|
| Xcode | `pgrep -x Xcode` | DerivedData、Products、Xcode 應用程式快取、simctl、CoreSimulator logs、CoreSimulator 快取、XCTestDevices、Interface Builder 快取、SwiftPM（兩個位置）、各平台 DeviceSupport、simulators 類的 iOS 模擬器與 runtime |
| Simulator | `pgrep -x Simulator` | simctl、CoreSimulator logs、CoreSimulator 快取、XCTestDevices、simulators 類的 iOS 模擬器與 runtime |
| 開機中的模擬器 | `pgrep -x launchd_sim`（每台開機中的模擬器各有一個，含 headless 與平行測試的 clone） | CoreSimulator 快取、XCTestDevices、simulators 類的 iOS 模擬器與 runtime |
| xcodebuild | `pgrep -x xcodebuild`（Xcode.app 沒開時，終端機的 `flutter build ipa`、`xcodebuild archive` 也會有） | DerivedData、Products、Xcode 應用程式快取、CoreSimulator 快取、XCTestDevices、SwiftPM（兩個位置）、simulators 類的 iOS 模擬器與 runtime |
| Google Chrome | `pgrep -x "Google Chrome"` | Chrome code_sign_clone、Chrome 快取 |
| Microsoft Edge | `pgrep -x "Microsoft Edge"` | Edge code_sign_clone、Edge 快取 |
| Cursor | `pgrep -x Cursor` | Cursor 快取 |
| Android Studio | `pgrep -f '^[^=]*Android Studio[^/]*\.app\|com\.intellij\.updater\.Runner .*Android Studio[^/]*\.app'`（含 Preview、更新程式，也含用它內建 Java 跑的 process；只在環境變數裡提到路徑的不算） | Gradle caches／daemon／.tmp、Kotlin/Native 舊版本、Robolectric android-all、Android SDK／build 快取、Android system-images 舊版本、Android Studio 快取、simulators 類的 AVD |
| Gradle daemon | `pgrep -f GradleDaemon` | Gradle caches／daemon／.tmp、Kotlin/Native 舊版本、Robolectric android-all、Android SDK／build 快取、Android system-images 舊版本 |
| Kotlin compile daemon | `pgrep -f KotlinCompileDaemon` | Gradle caches／daemon／.tmp、Kotlin/Native 舊版本、Android SDK／build 快取 |
| IntelliJ IDEA | `pgrep -f 'IntelliJ IDEA[^/]*\.app'` | Gradle caches／daemon／.tmp、Kotlin/Native 舊版本、Robolectric android-all、Android SDK／build 快取 |
| Android emulator | `pgrep -f qemu-system` | Gradle caches／daemon／.tmp、Android SDK／build 快取、Android system-images 舊版本、simulators 類的 AVD |
| flutter 指令 | `pgrep -f flutter_tools` | pub cache、Flutter SDK artifacts |
| Dart analysis server | `pgrep -f 'dart.*(analysis_server\|language-server)'` | pub cache、Flutter SDK artifacts |
| Kotlin LSP | `pgrep -f 'kotlin-server\|intellij-server'` | Kotlin LSP workspace 索引 |

Gradle daemon 在 Android Studio 關掉後還會常駐一段時間；急著清的話先跑 `./gradlew --stop`。

Flutter 相關兩項不把 Xcode、Android Studio 列為擁有者：它們開著不代表在用 Flutter。真的在 build Flutter
專案時（包含 Xcode 與 Gradle 發起的 build）會有 `flutter_tools` process；IDE 開著 Dart 專案時會有
analysis server，而它就是從 `bin/cache/dart-sdk` 執行的，也會讀 pub cache 的套件。

## 刻意不清的項目

以下只寫在 [disk-space-knowledge.md](disk-space-knowledge.md)，script 不處理：

| 項目 | 不自動化的理由 |
|---|---|
| 垃圾桶 | TCC（隱私權限）會擋，終端機沒有「完整磁碟取用權限」就讀不到 `~/.Trash`；而且清空是使用者的決定 |
| Android NDK、最新版與 AVD 在用的 system-images | 刪了要重新下載才能 build 原生程式碼／建 AVD，要判斷專案要哪個版本（舊版 system-images 由 `--simulators` 清）。AVD 預設只報告大小，加 `--simulators` 才清 |
| Claude Code／Codex 對話紀錄 | 刪了就不能 resume 舊 session；Claude Code 有自己的保留天數設定（只報告大小） |
| `~/Library/Application Support` 底下的 app 資料 | 裡面混著設定、登入狀態與快取，要逐個 app 判斷；見 [application-support.md](application-support.md) |
| 仍可使用且沒有更新版本的 iOS simulator runtime | 要判斷專案還要測哪些 iOS 版本（`--simulators` 只刪無法使用與已過時的） |
| Claude desktop VM（`vm_bundles`） | app 自己管理，刪了下次啟動會重新下載，而且可能正在使用 |
| Chrome 裝置端 AI 模型 | 要從 Chrome 設定關閉，直接刪會被重新下載 |
| Docker | 映像與 volume 可能有資料，要用 `docker system df` 看過再決定 |
| Time Machine 本機快照 | 屬於備份，由系統管理 |
| Xcode Archives | 要留著對應 dSYM 做 crash symbolication |

## 建議節奏

- **每月一次**：先跑 dry-run 看清單，確認沒問題再加 `--apply`（在 `mac/` 目錄執行）。

  ```bash
  ./clean-dev-mac.sh --preset standard --projects           # 專案目錄見 projects 類的 CLEAN_PROJECT_DIRS
  ./clean-dev-mac.sh --apply --preset standard --projects
  ```

- **磁碟吃緊時**：先結束 Xcode、Chrome、Android Studio 再跑，否則對應項目會被跳過；
  還不夠就照 [disk-space-knowledge.md](disk-space-knowledge.md) 從最大的項目手動處理。
- basic 可以放心排程；caches、projects 清了會讓下次 build 變慢，simulators 會刪掉模擬器裡的資料，建議手動跑。

## 選用：排程

本 repo 不提供安裝器，需要時自己建。以下範例只跑 basic。

launchd（每月 1 日 12:30；把 script 路徑換成 clone 的位置、`/Users/你的帳號` 換成自己的家目錄，
存成 `~/Library/LaunchAgents/local.clean-dev-mac.plist`）：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>local.clean-dev-mac</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>/Users/你的帳號/Projects/clean-dev-machine-cache/mac/clean-dev-mac.sh</string>
        <string>--apply</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Day</key>
        <integer>1</integer>
        <key>Hour</key>
        <integer>12</integer>
        <key>Minute</key>
        <integer>30</integer>
    </dict>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
    </dict>
    <key>StandardErrorPath</key>
    <string>/Users/你的帳號/logs/clean-dev-mac/launchd.err</string>
</dict>
</plist>
```

plist 裡一律寫完整路徑，不要寫 `~` 或 `$HOME`（`man launchd.plist` 沒有保證會展開）。script 自己會把 log 寫到
`LOG_DIR`（預設 `~/logs/clean-dev-mac/`），`launchd.err` 只用來記錄 launchd 啟動 script 時的錯誤。
手冊只說 `StandardErrorPath` 的檔案不存在時會建立，沒說會建立上層目錄，所以先 `mkdir -p ~/logs/clean-dev-mac`。

```bash
mkdir -p ~/logs/clean-dev-mac
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.clean-dev-mac.plist
launchctl bootout gui/$(id -u)/local.clean-dev-mac      # 移除
```

launchd 的 PATH 很短，沒設 `PATH` 的話 brew 等指令會找不到，對應項目會記成「沒有 brew，略過」。

crontab（`crontab -e`）：

```
30 12 1 * * /bin/bash "$HOME/Projects/clean-dev-machine-cache/mac/clean-dev-mac.sh" --apply >> "$HOME/logs/clean-dev-mac/cron.log" 2>&1
```

路徑換成 clone 的位置。script 自己會把 log 寫到 `LOG_DIR`（預設 `~/logs/clean-dev-mac/`）；`cron.log` 是用來記錄
cron 本身的啟動錯誤（例如路徑打錯、檔案不存在），script 印到終端機的輸出也會一併附在這裡。
`>>` 不會建立目錄，第一次排程前先 `mkdir -p ~/logs/clean-dev-mac`。

## 沙盒測試

要驗證 `--apply` 的行為時，不要在真的家目錄上跑。code_sign_clone 與 Claude Code 暫存不在 HOME
底下，外部指令也不看 HOME，所以三個變數都要一起設。`FLUTTER_ROOT`、`PUB_CACHE`、`CLEAN_PROJECT_DIRS` 同樣不走 HOME，
下面的 `env -i` 已經把它們清掉；要測 Flutter SDK 那一項就把 `FLUTTER_ROOT` 指到沙盒裡的假 SDK。
以下指令在 `mac/` 目錄執行：

```bash
FAKE=/tmp/fakehome
env -i HOME="$FAKE" PATH=/usr/bin:/bin LOG_DIR="$FAKE/logs" \
    CODE_SIGN_CLONE_BASE="$FAKE/csc" CLAUDE_TMP_DIR="$FAKE/ctmp" DISABLE_TOOL_COMMANDS=true \
    bash ./clean-dev-mac.sh --apply --projects "$FAKE/Projects"
```

擁有者 app 的判斷看的是整台機器的 process，所以沙盒測試時，真的有開著的 Chrome／Edge 仍然會讓對應項目被跳過。
