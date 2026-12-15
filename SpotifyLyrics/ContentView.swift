import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: PlaybackViewModel
    @State private var clientIDInput = ""
    @State private var showClientIDField = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    connectionBanner
                    if !viewModel.diagnostics.isEmpty {
                        Text(viewModel.diagnostics)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    previewCard
                    liveActivityCard
                    connectCard
                    settingsCard
                    Text(viewModel.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding()
            }
            .navigationTitle("Spotify 歌詞")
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
                Text("請到「設定 → SpotifyLyrics → 即時動態」開啟，並開啟「更頻繁的更新」，歌詞才能持續更新。")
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
            Text("預覽：與 CarPlay 即時動態相同畫面")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var lyricsPreview: some View {
        let centered = viewModel.lyricsCentered
        let size = viewModel.lyricFontSize
        return VStack(alignment: centered ? .center : .leading, spacing: 4) {
            previewLine(viewModel.previousLine2, size: size * 0.55, opacity: 0.45)
            previewLine(viewModel.previousLine, size: size * 0.68, opacity: 0.65)
            Text(viewModel.nowPlaying == nil ? "還沒有歌曲" : viewModel.currentLine)
                .id("current-\(viewModel.currentLineIndex ?? -1)")
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .font(.system(size: size, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(centered ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            previewLine(viewModel.nextLine, size: size * 0.68, opacity: 0.8)
            previewLine(viewModel.nextLine2, size: size * 0.55, opacity: 0.5)
        }
        .animation(.easeInOut(duration: 0.45), value: viewModel.currentLineIndex)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(alignment: .bottomTrailing) {
            Button {
                Task { await viewModel.forceResync() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.headline)
                    .padding(10)
                    .background(.thinMaterial, in: Circle())
            }
            .padding(12)
        }
    }

    @ViewBuilder
    private func previewLine(_ text: String, size: Double, opacity: Double) -> some View {
        if !text.isEmpty {
            Text(text)
                .font(.system(size: size))
                .foregroundStyle(.primary.opacity(opacity))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(viewModel.lyricsCentered ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: viewModel.lyricsCentered ? .center : .leading)
        }
    }

    // MARK: Connect

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("連接 Spotify App").font(.headline)
            if viewModel.isRemoteConnected && !showClientIDField {
                Button("重新連接") { showClientIDField = true }
                    .buttonStyle(.bordered)
            }
            if !viewModel.isRemoteConnected || showClientIDField {
            TextField("Spotify Client ID", text: $clientIDInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
            Button("連接 Spotify") {
                viewModel.remote.clientID = clientIDInput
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
            Text("即時動態外觀").font(.headline)
            Text("字體大小 \(Int(viewModel.lyricFontSize)) pt").font(.subheadline)
            Slider(value: $viewModel.lyricFontSize, in: 18...40, step: 1)
            Text("歌詞時間校正").font(.subheadline)
            Slider(value: $viewModel.lyricOffset, in: -2...2, step: 0.1)
            Text(String(format: "%+.1f 秒（正值＝歌詞提早出現）", viewModel.lyricOffset))
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("簡體歌詞轉繁體", isOn: $viewModel.convertToTraditional)
            Toggle("鎖定時保持歌詞更新", isOn: $viewModel.keepAliveEnabled)
            Toggle("保持螢幕常亮", isOn: $viewModel.keepScreenAwake)
            Toggle("藍牙背景保持運作（實驗）", isOn: $viewModel.bluetoothKeepAliveEnabled)
            Text("開啟後 App 會在背景保持運作（無聲，不影響 Spotify 播放），即時動態才不會停住；會多耗一些電。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
