import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = PlaybackViewModel()
    @State private var clientIDInput = ""
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    nowPlayingCard
                    accountCard
                    settingsCard
                    carPlayCard
                }
                .padding()
            }
            .navigationTitle("Spotify 歌詞")
        }
        .onAppear {
            clientIDInput = viewModel.spotify.clientID
            viewModel.start()
        }
        .onOpenURL { url in
            viewModel.handleRemoteURL(url)
        }
        .onChange(of: scenePhase) { _, phase in
            // Polling only runs while the app is in the foreground.
            // See README: background updates need an APNs push server.
            if phase == .active {
                viewModel.start()
            }
        }
    }

    // MARK: Cards

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let track = viewModel.nowPlaying {
                Text(track.title)
                    .font(.title3.bold())
                Text(track.artist)
                    .foregroundStyle(.secondary)
                Divider()
                Text(viewModel.currentLine)
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                if !viewModel.nextLine.isEmpty {
                    Text(viewModel.nextLine)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ProgressView(value: viewModel.positionSeconds,
                             total: max(Double(track.durationMs) / 1000, 1))
            } else {
                Text("還沒有歌曲")
                    .font(.title3.bold())
                Text("在 Spotify 播放一首歌，歌詞會自動出現在這裡、鎖定畫面的即時動態，以及 CarPlay 儀表板上。")
                    .foregroundStyle(.secondary)
            }
            Text(viewModel.statusMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("播放偵測").font(.headline)
            Text("免登入模式：直接讀取系統正在播放的歌曲，不需要 Spotify Premium。登入 Spotify 則改用 Spotify API（需要 Premium 帳號建立的 Client ID）。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if viewModel.spotify.isLoggedIn {
                Button("登出 Spotify", role: .destructive) {
                    Task { await viewModel.logout() }
                }
            } else {
                TextField("Spotify Client ID", text: $clientIDInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                Button("登入 Spotify") {
                    viewModel.spotify.clientID = clientIDInput
                    Task { await viewModel.login() }
                }
                .buttonStyle(.borderedProminent)
                Text("Client ID 在 developer.spotify.com/dashboard 建立 App 後取得，Redirect URI 請填 spotifylyrics://callback。不需要 Client Secret。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Divider()
            Button("連接 Spotify App（免 Premium 測試）") {
                viewModel.spotify.clientID = clientIDInput
                viewModel.connectRemote()
            }
            .buttonStyle(.borderedProminent)
            Text("透過 Spotify App 本身讀取播放進度，不經過 Web API。需要先填 Client ID，並在 Spotify App 裡同意授權。")
                .font(.footnote)
                .foregroundStyle(.secondary)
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

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("歌詞時間校正").font(.headline)
            Slider(value: $viewModel.lyricOffset, in: -2...2, step: 0.1)
            Text(String(format: "%+.1f 秒（正值＝歌詞提早出現）", viewModel.lyricOffset))
                .font(.footnote)
                .foregroundStyle(.secondary)
            Divider()
            Text("即時動態外觀").font(.headline)
            Picker("歌詞對齊", selection: $viewModel.lyricsCentered) {
                Text("置中").tag(true)
                Text("靠左").tag(false)
            }
            .pickerStyle(.segmented)
            Text("字體大小").font(.subheadline)
            Slider(value: $viewModel.lyricFontSize, in: 18...40, step: 1)
            Toggle("鎖定時保持歌詞更新", isOn: $viewModel.keepAliveEnabled)
            Text("開啟後 App 會在背景保持運作（無聲，不影響 Spotify 播放），即時動態才不會停住；會多耗一些電。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(String(format: "現在這句 %.0f pt，前後句依比例縮放", viewModel.lyricFontSize))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var carPlayCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CarPlay").font(.headline)
            Text("需要 iOS 26 以上。歌詞即時動態開始後，接上 CarPlay 就會自動出現在儀表板（Dashboard）；若沒看到，請在 CarPlay 的「設定」確認「即時動態」已開啟。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
