import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: PlaybackViewModel
    @State private var clientIDInput = ""
    @State private var showClientIDField = false
    @State private var showClientIDHelp = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    connectionBanner
                    previewCard
                    connectCard
                    liveActivityCard
                    settingsCard
                    if !viewModel.diagnostics.isEmpty {
                        Text(viewModel.diagnostics)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding()
            }
            .navigationTitle("Carplay Lyrics")
        }
        .onAppear {
            clientIDInput = viewModel.remote.clientID
            viewModel.start()
        }
        .onOpenURL { url in
            viewModel.handleRemoteURL(url)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.start()
            }
        }
    }

    // MARK: Connection banner

    private var connectionBanner: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(viewModel.isRemoteConnected ? Color.green : Color.orange)
                .frame(width: 12, height: 12)
            Text(viewModel.isRemoteConnected ? "已連接 Spotify" : "尚未連接 Spotify")
                .font(.headline)
                .foregroundStyle(viewModel.isRemoteConnected ? Color.green : Color.orange)
            Spacer()
            if viewModel.isRemoteConnected {
                Text(viewModel.nowPlaying?.isPlaying == true ? "播放中" : "已暫停")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(
            (viewModel.isRemoteConnected ? Color.green : Color.orange).opacity(0.15),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }

    // MARK: Live Activity status

    private var liveActivityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("即時動態").font(.headline)
            HStack(spacing: 10) {
                Circle()
                    .fill(viewModel.liveActivityOn ? Color.green : Color.red)
                    .frame(width: 12, height: 12)
                Text(viewModel.liveActivitiesEnabled
                     ? (viewModel.liveActivityOn ? "即時動態顯示中" : "即時動態已關閉")
                     : "即時動態權限未開啟")
                    .foregroundStyle(viewModel.liveActivityOn ? Color.green : Color.red)
                Spacer()
                if viewModel.liveActivityOn {
                    Button("關閉") { Task { await viewModel.setLiveActivityEnabled(false) } }
                        .buttonStyle(.bordered)
                        .frame(width: 110)
                } else {
                    Button("開啟") { Task { await viewModel.setLiveActivityEnabled(true) } }
                        .buttonStyle(.borderedProminent)
                        .frame(width: 110)
                        .disabled(!viewModel.liveActivitiesEnabled)
                }
            }
            if !viewModel.liveActivitiesEnabled {
                Text("請到「設定 → Carplay Lyrics → 即時動態」開啟，並開啟「更頻繁的更新」，歌詞才能持續更新。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Preview — identical layout to the CarPlay Live Activity

    private var previewCard: some View {
        VStack(spacing: 10) {
            lyricsPreview
            Text("預覽：與鎖定畫面即時動態相同排版（CarPlay 依車機尺寸略有差異）")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var lyricsPreview: some View {
        // Same card view as the Live Activity, at Lock Screen card
        // proportions (full width, fixed height, black background).
        LyricsCardView(
            previousLine: viewModel.previousLine,
            currentLine: viewModel.nowPlaying == nil ? "還沒有歌曲" : viewModel.currentLine,
            nextLine: viewModel.nextLine,
            fontSize: viewModel.lyricFontSize,
            centered: viewModel.lyricsCentered,
            lineIndex: viewModel.currentLineIndex ?? -1
        )
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .center)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 24))
        .foregroundStyle(.white)
        .overlay(alignment: .bottomTrailing) {
            Button {
                Task { await viewModel.forceResync() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption2)
                    .padding(4)
                    .background(.thinMaterial, in: Circle())
            }
            .padding(6)
        }
    }

    // MARK: Connection banner

    private var connectionBanner: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(viewModel.isRemoteConnected ? Color.green : Color.orange)
                .frame(width: 12, height: 12)
            Text(viewModel.isRemoteConnected ? "已連接 Spotify" : "尚未連接 Spotify")
                .font(.headline)
                .foregroundStyle(viewModel.isRemoteConnected ? Color.green : Color.orange)
            Spacer()
            if viewModel.isRemoteConnected {
                Text(viewModel.nowPlaying?.isPlaying == true ? "播放中" : "已暫停")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(
            (viewModel.isRemoteConnected ? Color.green : Color.orange).opacity(0.15),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }

    // MARK: Live Activity status

    private var liveActivityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("即時動態").font(.headline)
            HStack(spacing: 10) {
                Circle()
                    .fill(viewModel.liveActivityOn ? Color.green : Color.red)
                    .frame(width: 12, height: 12)
                Text(viewModel.liveActivitiesEnabled
                     ? (viewModel.liveActivityOn ? "即時動態顯示中" : "即時動態已關閉")
                     : "即時動態權限未開啟")
                    .foregroundStyle(viewModel.liveActivityOn ? Color.green : Color.red)
                Spacer()
                if viewModel.liveActivityOn {
                    Button("關閉") { Task { await viewModel.setLiveActivityEnabled(false) } }
                        .buttonStyle(.bordered)
                        .frame(width: 110)
                } else {
                    Button("開啟") { Task { await viewModel.setLiveActivityEnabled(true) } }
                        .buttonStyle(.borderedProminent)
                        .frame(width: 110)
                        .disabled(!viewModel.liveActivitiesEnabled)
                }
            }
            if !viewModel.liveActivitiesEnabled {
                Text("請到「設定 → Carplay Lyrics → 即時動態」開啟，並開啟「更頻繁的更新」，歌詞才能持續更新。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Preview — identical layout to the CarPlay Live Activity

    private var previewCard: some View {
        VStack(spacing: 10) {
            lyricsPreview
            Text("預覽：與鎖定畫面即時動態相同排版（CarPlay 依車機尺寸略有差異）")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var lyricsPreview: some View {
        let centered = viewModel.lyricsCentered
        let size = viewModel.lyricFontSize
        return VStack(alignment: centered ? .center : .leading, spacing: 4) {
            previewLine(viewModel.previousLine, size: size * 0.68, opacity: 0.65)
            CurrentLyricText(text: viewModel.nowPlaying == nil ? "還沒有歌曲" : viewModel.currentLine, fontSize: size, centered: centered)
                .id("current-\(viewModel.currentLineIndex ?? -1)")
                .transition(.move(edge: .bottom).combined(with: .opacity))
            previewLine(viewModel.nextLine, size: size * 0.68, opacity: 0.8)
        }
        .animation(.easeInOut(duration: 0.45), value: viewModel.currentLineIndex)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .center)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(alignment: .bottomTrailing) {
            Button {
                Task { await viewModel.forceResync() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption2)
                    .padding(4)
                    .background(.thinMaterial, in: Circle())
            }
            .padding(6)
        }
    }

    @ViewBuilder
    private func previewLine(_ text: String, size: Double, opacity: Double) -> some View {
        if !text.isEmpty {
            Text(text)
                .font(.system(size: size))
                .foregroundStyle(.primary.opacity(opacity))
                .lineLimit(2)
                .minimumScaleFactor(0.4)
                .multilineTextAlignment(viewModel.lyricsCentered ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: viewModel.lyricsCentered ? .center : .leading)
        }
    }

    // MARK: Connect

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("連接 Spotify App").font(.headline)
            if viewModel.isRemoteConnected && !showClientIDField {
                Button("重新連接") { clientIDInput = viewModel.remote.clientID; showClientIDField = true }
                    .buttonStyle(.bordered)
            }
            if !viewModel.isRemoteConnected || showClientIDField {
            DisclosureGroup("如何取得 Client ID", isExpanded: $showClientIDHelp) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. 前往 Spotify 開發者網站並登入你的 Spotify 帳號")
                    Link("developer.spotify.com/dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                    Text("2. 點「Create app」建立應用程式，名稱任意")
                    Text("3. Redirect URI 填入 carplaylyrics://callback")
                    Text("4. 勾選 iOS SDK，並填入 Bundle ID（SideStore 安裝後在 App 資訊裡查看，含團隊代碼的完整 ID）")
                    Text("5. 建立後在 Settings 頁面複製 Client ID，貼到下方欄位")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }
            .font(.subheadline)
            TextField("Spotify Client ID", text: $clientIDInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            Button("連接 Spotify") {
                let trimmed = clientIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { viewModel.remote.clientID = trimmed }
                showClientIDField = false
                viewModel.connectRemote()
            }
            .buttonStyle(.borderedProminent)
            Text("透過 Spotify App 本身讀取播放進度，不需要 Premium。已儲存 Client ID 時，開啟 App 會自動連接。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Divider()
            if viewModel.isDemoMode {
                Button("停止示範") { Task { await viewModel.stopDemo() } }
            } else {
                Button("先用示範模式測試即時動態") { viewModel.startDemo() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Settings

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("功能設定").font(.headline)
            HStack {
                Text("字體大小").font(.subheadline)
                Spacer()
                Button("−") { viewModel.lyricFontSize = max(18, viewModel.lyricFontSize - 1) }
                    .buttonStyle(.bordered)
                Text("\(Int(viewModel.lyricFontSize)) pt")
                    .font(.subheadline).monospacedDigit()
                    .frame(minWidth: 104)
                Button("+") { viewModel.lyricFontSize = min(40, viewModel.lyricFontSize + 1) }
                    .buttonStyle(.bordered)
            }
            HStack {
Text("歌詞時間校正").font(.subheadline)
                Spacer()
                Button("−") { viewModel.lyricOffset = max(-5, viewModel.lyricOffset - 0.5) }
                    .buttonStyle(.bordered)
                Text(viewModel.lyricOffset > 0.05 ? String(format: "提早 %.1f 秒", viewModel.lyricOffset) : viewModel.lyricOffset < -0.05 ? String(format: "延後 %.1f 秒", -viewModel.lyricOffset) : "0.0 秒")
                    .font(.subheadline).monospacedDigit()
                    .frame(minWidth: 104)
                Button("+") { viewModel.lyricOffset = min(5, viewModel.lyricOffset + 0.5) }
                    .buttonStyle(.bordered)
            }
            Toggle("簡體歌詞轉繁體", isOn: $viewModel.convertToTraditional)
            Toggle("鎖定時保持歌詞更新", isOn: $viewModel.keepAliveEnabled)
            Toggle("藍牙背景保持運作", isOn: $viewModel.bluetoothKeepAliveEnabled)
            Toggle("定位背景保持運作", isOn: $viewModel.locationKeepAliveEnabled)
            Text("定位只用來保持背景運作，不記錄、不上傳你的位置；預設關閉，不開也能用，只是鎖定時歌詞可能較不穩定。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("保持螢幕常亮", isOn: $viewModel.keepScreenAwake)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
// cleanup
