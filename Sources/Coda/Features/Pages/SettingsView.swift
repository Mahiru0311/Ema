import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var account: AccountStore
    @StateObject private var accountsPresentation = MusicAccountsPresentation()
    @Environment(\.openDestination) private var openDestination
    @StateObject private var storageModel = StorageSpaceModel()
    @State private var automaticCacheLimitMB: Int?
    @State private var showsDisclaimer = false
    @StateObject private var customSourcesPresentation = CustomSourcesPresentation()
    @StateObject private var fileImporter = FilePicker()
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif

    private enum SettingsPage: Hashable {
        case customSources
        case storage
        case about
        case licenses
    }

    private var usesMainColumn: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        true
        #endif
    }

    var body: some View {
        settingsForm
            .accessibilityIdentifier("settingsForm")
    }

    private var settingsForm: some View {
        Form {
            Group {
                MusicAccountsSection(presentation: accountsPresentation)

                Section("音源与播放") {
                    NavigationLink(value: SettingsPage.customSources) {
                        Label("自定义音源", systemImage: "puzzlepiece.extension")
                    }
                    .pageFormNavigationRow()

                    #if os(iOS)
                    Toggle(isOn: $settings.keepNowPlayingAwake) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                            Text("播放页常亮")
                            Text("停留在播放页时屏幕不会自动锁定")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityLabel("播放页常亮")
                    .accessibilityHint("停留在播放页时屏幕不会自动锁定")
                    Toggle(isOn: $settings.mixWithOtherApps) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.tight) {
                            Text("允许与其他应用同时播放")
                            Text("锁屏、控制中心与车载将不显示播放的歌曲")
                                .font(Theme.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityLabel("允许与其他应用同时播放")
                    .accessibilityHint("锁屏、控制中心与车载将不显示播放的歌曲")
                    #endif
                }

                #if os(macOS)
                AutoMixSettingsSection()

                Section("外观与快捷键") {
                    Toggle("桌面歌词", isOn: $settings.showDesktopLyrics)
                    if settings.showDesktopLyrics {
                        Toggle("桌面歌词水平居中", isOn: $settings.desktopLyricsCentered)
                    }
                    NavigationLink(value: Destination.shortcuts) {
                        Label("快捷键", systemImage: "keyboard")
                    }
                    .pageFormNavigationRow()
                }
                #endif

                Section("存储") {
                    NavigationLink(value: SettingsPage.storage) {
                        LabeledContent {
                            HStack(spacing: 6) {
                                if settings.autoClearCacheOnLaunch {
                                    Text("自动清理")
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(Theme.accent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Theme.accent.opacity(0.12), in: Capsule())
                                }
                                Text(storageModel.snapshot.map { formatBytes($0.appBytes) } ?? "—")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        } label: {
                            Label("存储与清除缓存", systemImage: "internaldrive")
                        }
                    }
                    .pageFormNavigationRow()
                }

                Section("关于") {
                    NavigationLink(value: SettingsPage.about) {
                        Label("关于 Ema 与更新", systemImage: "info.circle")
                    }
                    .pageFormNavigationRow()
                }
            }
            .pageFormRows()
        }
        .pageFormStyle()
        .nativeTabBarScrolling()
        .modifier(MusicAccountsPresenter(presentation: accountsPresentation))
        .task {
            if storageModel.snapshot == nil {
                await storageModel.reload()
            }
        }
        .navigationDestination(for: SettingsPage.self) { page in
            switch page {
            case .customSources:
                customSourcesPage
            case .storage:
                StorageAndCacheView(
                    model: storageModel,
                    automaticLimitMB: $automaticCacheLimitMB,
                    onManageDownloads: { openDestination(.downloaded) }
                )
            case .about:
                aboutPage
            case .licenses:
                OpenSourceLicensesView()
            }
        }
    }

    private var customSourcesPage: some View {
        Form {
            CustomSourcesSection(presentation: customSourcesPresentation)
                .pageFormRows()
        }
        .pageFormStyle()
        .navigationTitle("自定义音源")
        .modifier(CustomSourcesPresenter(presentation: customSourcesPresentation))
        .filePickerHost(fileImporter)
        #if os(iOS)
        .environment(\.editMode, $editMode)
        #endif
    }

    private var aboutPage: some View {
        Form {
            Group {
                if usesMainColumn {
                    AboutSections(licensesRoute: Destination.openSourceLicenses, showsDisclaimer: $showsDisclaimer)
                } else {
                    AboutSections(licensesRoute: SettingsPage.licenses, showsDisclaimer: $showsDisclaimer)
                }
            }
            .pageFormRows()
        }
        .pageFormStyle()
        .navigationTitle("关于 Ema")
        .sheet(isPresented: $showsDisclaimer) { DisclaimerView() }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
