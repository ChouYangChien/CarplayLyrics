# Carplay Lyrics — Spotify 即時歌詞（即時動態 + CarPlay）

一個 iOS App：跟著 iPhone 上 Spotify 正在播放的歌曲，把同步歌詞即時顯示在

- App 內預覽
- 鎖定畫面 / 動態島的**即時動態（Live Activity）**
- **CarPlay 儀表板（Dashboard）**（iOS 26 以上，系統會自動把即時動態呈現在 CarPlay）

顯示方式是三句置中：上一句、當前句、下一句，當前句最大最亮。

## 運作方式

- 播放狀態透過 **Spotify iOS App Remote SDK** 直接向同一台 iPhone 上的 Spotify App 讀取，**不需要 Spotify Premium**，也不使用 Spotify Web API。
- 歌詞依序向 **LRCLIB（精確比對）→ 網易雲音樂 → LRCLIB（放寬搜尋）**查詢；查不到或查詢失敗會自動重試。
- 簡體歌詞可自動轉繁體（預設開啟，可在 App 內關閉）。
- 歌詞時間可用 App 內的 +/− 按鈕微調（提早/延後，最多 2 秒）。

## 限制

- 需要 iOS 26 以上，CarPlay 才會顯示即時動態；CarPlay 設定裡也要開啟「即時動態」。
- iOS 在鎖定螢幕或使用其他 App 時可能暫停本 App，導致即時動態歌詞延遲。App 內提供「鎖定時保持歌詞更新」「藍牙背景保持運作」「定位背景保持運作」三個保持運作開關（只在播放中運作，暫停 60 秒後自動停止省電），效果依系統狀態而定。
- 「定位背景保持運作」預設關閉，需要使用者自行開啟並允許定位；定位只用來讓 App 在背景保持運作（使用降低精確度），App 不記錄、不上傳位置。不開啟也能使用，只是鎖定時歌詞可能較不穩定。
- 免費 Apple ID 簽章下無法使用 APNs 推播更新即時動態；推播方案需要付費 Apple Developer 帳號。

## 第一步：在 Spotify 建立 App，取得 Client ID

1. 到 <https://developer.spotify.com/dashboard> 登入，點 **Create app**。
2. App name / description 隨意填（建議不要包含「Spotify」字樣）。
3. **Redirect URIs** 填入（必須一字不差，填完按 Add）：
   ```
   carplaylyrics://callback
   ```
4. 「Which API/SDKs are you planning to use?」勾選 **iOS**，並登記 Bundle ID：
   - 用 Xcode 直接安裝：`com.github.chouyangchien.carplaylyrics`
   - 用 SideStore 安裝：SideStore 會在 Bundle ID 後面加上你的 Team ID 後綴，要登記**加了後綴的完整 Bundle ID**（在 SideStore 的 App 詳情裡可以看到），只登記原始 ID 會出現授權失敗。
5. 建立後複製 **Client ID**（不需要 Client Secret），貼到 Carplay Lyrics 的「連接 Spotify」欄位。

## 用 SideStore 安裝（不需要 Mac）

專案內附 GitHub Actions 流程（`.github/workflows/build-ipa.yml`），會在 macOS runner 上編譯出**未簽章 IPA** 並發布到 Releases，再由 SideStore 用你的 Apple ID 簽章安裝：

1. 到 repo 的 **Releases** 下載最新 `CarplayLyrics-unsigned.ipa`。
2. 把 IPA 傳到 iPhone，在 SideStore 的 **My Apps → +** 選這個 IPA 安裝。**如果 SideStore 問要不要保留 App Extensions，一定要保留**，即時動態就在那個 widget extension 裡。
3. 免費 Apple ID 簽章 7 天到期，記得在 SideStore 裡 refresh；主 App + widget extension 會用掉 2 個 App ID。

本專案**沒有使用 App Group**，所以免費 Apple ID 簽章下即時動態也能運作。

## 用 Xcode 建置

需要 Mac + Xcode 26（iOS 26 SDK）與 [XcodeGen](https://github.com/yonaskolb/XcodeGen)：

```bash
brew install xcodegen
python3 scripts/generate_icon.py   # 產生 App 圖示
xcodegen generate                  # 依 project.yml 產生 CarplayLyrics.xcodeproj
open CarplayLyrics.xcodeproj
```

在 Xcode 裡對 **CarplayLyrics** 與 **LyricsWidget** 兩個 target 都選好你的 Team（*Signing & Capabilities* → *Automatically manage signing*），連上 iPhone 按 ▶ Run。若 Bundle ID 被占用，改 `project.yml` 裡的 `com.github.chouyangchien.carplaylyrics`（widget 與測試的後綴一起改），並同步更新 Spotify Dashboard 登記的 Bundle ID，再重新 `xcodegen generate`。

## 使用

1. 開啟 Carplay Lyrics，貼上 Client ID，點「連接 Spotify」完成授權（之後開啟 App 會自動連接，斷線也會自動重連）。
2. 在 iPhone 的 Spotify 播放歌曲，歌詞會自動同步並啟動即時動態；接上 CarPlay 後儀表板會顯示三句歌詞。
3. 歌詞快慢不準時，用 App 裡的「歌詞時間校正」+/− 微調；字體大小也可調整。
4. 即時動態右下角有同步按鈕，可強制重新同步；滑掉 App 會自動關閉即時動態。

CarPlay 沒出現時依序檢查：iPhone 是否 iOS 26+ → CarPlay「設定」裡的「即時動態」是否開啟 → iPhone「設定 → App → Carplay Lyrics → 即時動態」是否開啟（「更頻繁的更新」建議開啟）→ 儀表板畫面是否已滑到顯示即時動態的那一頁。

## 檔案

| 路徑 | 說明 |
| --- | --- |
| `project.yml` | XcodeGen 專案定義（App + Widget extension + 測試） |
| `CarplayLyrics/ContentView.swift` | 主畫面（預覽、連接、設定、診斷） |
| `CarplayLyrics/PlaybackViewModel.swift` | 播放狀態、歌詞時鐘、保持運作與省電控制 |
| `CarplayLyrics/SpotifyRemoteService.swift` | Spotify App Remote 連接與播放狀態輪詢 |
| `CarplayLyrics/LyricsService.swift` | 歌詞查詢（LRCLIB → 網易雲 → LRCLIB 放寬搜尋） |
| `CarplayLyrics/LiveActivityManager.swift` | 即時動態的啟動 / 更新 / 結束 |
| `CarplayLyrics/BackgroundKeepAlive.swift` | 鎖定時保持更新（音訊） |
| `CarplayLyrics/BluetoothKeepAlive.swift` | 藍牙背景保持運作 |
| `CarplayLyrics/LocationKeepAlive.swift` | 定位背景保持運作 |
| `CarplayLyrics/TraditionalChinese.swift` | 簡體轉繁體 |
| `Shared/` | App 與 Widget 共用：ActivityAttributes、LRC 解析器、同步 Intent |
| `LyricsWidget/` | 即時動態 UI（鎖定畫面 / 動態島 / CarPlay 共用） |
| `scripts/generate_icon.py` | 建置時產生 App 圖示 |
| `CarplayLyricsTests/` | LRC 解析器單元測試 |
