# SpotifyLyrics — Spotify 即時歌詞（即時動態 + CarPlay）

一個 iOS App：跟著你 Spotify 正在播放的歌曲，把同步歌詞即時顯示在

- App 內
- 鎖定畫面 / 動態島的 **即時動態（Live Activity）**
- **CarPlay 儀表板（Dashboard）**（需要 iOS 26 以上，系統會自動把即時動態呈現在 CarPlay）

## 先說清楚的限制（很重要）

1. **Spotify 官方 Web API 沒有歌詞 endpoint。** 本專案用 Spotify API 取得「正在播放哪首歌、播放到第幾秒」，歌詞則來自免費、免金鑰的社群歌詞資料庫 [LRCLIB](https://lrclib.net)。所以有些歌（尤其冷門或新歌）可能找不到同步歌詞，App 會直接告訴你。
2. **CarPlay 顯示即時動態是 iOS 26 的功能。** iOS 25 以下只能在 iPhone 鎖定畫面 / 動態島看到。
3. **背景更新的限制：** iOS 不允許一般 App 在背景無限輪詢。目前版本在 App 於前景時每秒向 Spotify 同步一次、本地以 0.2 秒間隔推算歌詞行；切到背景或鎖定後，系統可能暫停 App，即時動態會停在最後一行。要做到「鎖定手機開車、整首歌歌詞持續更新」，正式做法是加一台小伺服器：由伺服器輪詢 Spotify，再用 ActivityKit push（APNs）更新即時動態。這是下一步，見文末。
4. **Spotify Developer App 的限制：** 新建立的 App 預設在 Development Mode，擁有者帳號需要 Spotify Premium，且只能加入少數手動指定的使用者（適合個人使用；要上架給大眾需要另外申請 quota extension，歌詞授權也要另外處理）。

## 你需要準備

- Mac + Xcode 26（或至少支援 iOS 26 SDK 的版本）
- iPhone（iOS 26 以上才能在 CarPlay 看到；即時動態本身 iOS 16.2+ 即可）
- Apple ID（免費帳號可安裝到自己的手機，簽章有效期 7 天；付費開發者帳號為 1 年）
- Spotify 帳號（建議 Premium）
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)：`brew install xcodegen`

## 用 SideStore 安裝（不需要 Mac）

專案內附 GitHub Actions 流程（`.github/workflows/build-ipa.yml`），會在 macOS runner 上編譯出**未簽章 IPA**，再由 SideStore 用你的 Apple ID 簽章安裝：

1. 把本專案推到你自己的 GitHub repo（公開 repo 的 macOS runner 免費；私人 repo 會消耗 Actions 分鐘數）。
2. 到 repo 的 **Actions** 分頁，執行 **Build unsigned IPA (SideStore)**（push 到 `main` 也會自動執行）。
3. 執行完成後，在該次 run 的 **Artifacts** 下載 `SpotifyLyrics-unsigned-ipa`，解開得到 `SpotifyLyrics-unsigned.ipa`。
4. 把 IPA 傳到 iPhone，在 SideStore 的 **My Apps → +** 選這個 IPA 安裝。**如果 SideStore 問要不要保留 App Extensions，一定要保留**，即時動態（Live Activity）就在那個 widget extension 裡；移除它就只剩主 App、沒有歌詞即時動態。
5. 免費 Apple ID 簽章 7 天到期，記得在 SideStore 裡 refresh；主 App + widget extension 會用掉 2 個 App ID。

本專案**沒有使用 App Group**，所以免費 Apple ID 簽章下即時動態也能運作（許多需要 App Group 的 App 在免費簽章下 widget / 即時動態會失效，這個不會）。

## 第一步：在 Spotify 建立 App

1. 到 <https://developer.spotify.com/dashboard> 登入，點 **Create app**。
2. App name / description 隨意填。
3. **Redirect URIs** 填入（必須一字不差）：
   ```
   spotifylyrics://callback
   ```
4. 「Which API/SDKs are you planning to use?」勾選 **Web API**。
5. 建立後複製 **Client ID**（不需要 Client Secret，本專案用 PKCE 登入，不會把 secret 放進 App）。
6. 如果你的 Spotify 帳號不是這個 Developer App 的擁有者，到 App 設定裡的 **User Management** 把該帳號 email 加進去。

## 第二步：產生 Xcode 專案並安裝到 iPhone

```bash
cd SpotifyLyrics        # 本專案資料夾
xcodegen generate       # 依 project.yml 產生 SpotifyLyrics.xcodeproj
open SpotifyLyrics.xcodeproj
```

在 Xcode 裡：

1. 選取專案 → **SpotifyLyrics** target → *Signing & Capabilities*，勾選 *Automatically manage signing*，Team 選你的 Apple ID。
2. 同樣對 **LyricsWidget** target 做一次。
3. 如果 Bundle ID 被占用，把 `project.yml` 裡的 `com.chien.spotifylyrics` 改成你自己的（兩個 target 和 widget 的後綴一起改），再重新 `xcodegen generate`。
4. iPhone 用傳輸線或 Wi-Fi 連上 Mac，選你的 iPhone 為執行目標，按 ▶ Run。
5. 第一次安裝若手機跳出「未受信任的開發者」，到 iPhone「設定 → 一般 → VPN 與裝置管理」信任你的 Apple ID。

## 第三步：使用

1. 先不用登入，點 App 裡的 **「先用示範模式測試即時動態」**，鎖定手機確認即時動態有出現；接上 CarPlay 確認儀表板有顯示。這一步能先驗證你的 iOS / 車機支援。
2. 回到 App，貼上 Client ID，點 **「登入 Spotify」** 完成授權。
3. 在 Spotify 播放一首歌（任何裝置都可以：手機、電腦、車機上的 Spotify），回到本 App，歌詞會自動同步，並啟動即時動態。
4. 歌詞快慢不準時，用 App 裡的「歌詞時間校正」滑桿微調（±2 秒）。

CarPlay 沒出現時依序檢查：iPhone 是否 iOS 26+ → CarPlay「設定」裡的「即時動態」是否開啟 → iPhone「設定 → App → Spotify 歌詞 → 即時動態」是否開啟 → 儀表板畫面是否已滑到顯示即時動態的那一頁。

## 架構

```
Spotify Web API  /me/player/currently-playing   （每 1 秒，前景）
        │  歌曲、進度 progress_ms、播放狀態
        ▼
PlaybackViewModel ── 本地時鐘每 0.2 秒推算目前位置 ──► 目前歌詞行
        ▲                                                    │
LRCLIB  /api/get（精確比對）→ /api/search（備援）            ▼
        同步歌詞（LRC）                          LiveActivityManager
                                                             │
                                          ActivityKit 即時動態（鎖定畫面 / 動態島
                                          / iOS 26 CarPlay 儀表板）
```

- 登入：Authorization Code + PKCE（`ASWebAuthenticationSession`），refresh token 存 Keychain，不存 Client Secret。
- 只申請唯讀 scope：`user-read-currently-playing`、`user-read-playback-state`。不會控制你的播放。
- 歌詞只在換歌時抓一次並快取；即時動態只在「換行 / 播放暫停」時更新，不浪費更新預算。Info.plist 已開啟 `NSSupportsLiveActivitiesFrequentUpdates`。

## 檔案

| 路徑 | 說明 |
| --- | --- |
| `project.yml` | XcodeGen 專案定義（App + Widget extension + 測試） |
| `SpotifyLyrics/ContentView.swift` | 主畫面（目前歌曲、登入、校正、示範模式） |
| `SpotifyLyrics/PlaybackViewModel.swift` | 輪詢、本地時鐘、歌詞行計算 |
| `SpotifyLyrics/SpotifyService.swift` | PKCE 登入、token 管理、currently-playing |
| `SpotifyLyrics/LyricsService.swift` | LRCLIB 抓歌詞（精確比對 + 搜尋備援 + 快取） |
| `SpotifyLyrics/LiveActivityManager.swift` | 即時動態的啟動 / 更新 / 結束 |
| `Shared/` | App 與 Widget 共用：ActivityAttributes、LRC 解析器 |
| `LyricsWidget/` | 即時動態 UI（鎖定畫面 / 動態島 / CarPlay 共用同一份） |
| `SpotifyLyricsTests/` | LRC 解析器單元測試 |

## 下一步（要做到開車全程自動更新）

加一台小型後端（例如一台常駐主機或雲端函數）：

1. App 啟動即時動態時用 `pushType: .token` 取得 push token，連同 Spotify refresh token 一起交給後端保管。
2. 後端每秒輪詢 Spotify currently-playing，換行時透過 APNs（`apns-push-type: liveactivity`，topic 為 `<bundle-id>.push-type.liveactivity`）推送新的 `content-state`。
3. 這需要付費 Apple Developer 帳號的 APNs 金鑰（.p8），且後端要安全保管 refresh token。

這部分我可以接著幫你寫；先確認示範模式在你的 CarPlay 上顯示正常，再決定要不要加上。
