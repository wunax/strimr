import SwiftUI

@MainActor
struct SettingsView: View {
    @Environment(SessionManager.self) private var sessionManager

    var body: some View {
        ParentalSettingsLock { settingsList }
            .navigationTitle("settings.title")
    }

    /// Only worth naming when another profile could have different settings.
    private var profileName: String? {
        guard sessionManager.profiles.count > 1 else { return nil }
        return sessionManager.activeProfile?.name
    }

    private var settingsList: some View {
        List {
            if let profile = sessionManager.activeProfile, profile.isChild {
                Section {
                    NavigationLink {
                        ParentalControlsEditorView(profileID: profile.id)
                    } label: {
                        Label("parental.section.title", systemImage: "figure.and.child.holdinghands")
                    }
                }
            }

            if sessionManager.canManageAccounts {
                Section {
                    NavigationLink {
                        AccountsSettingsView()
                    } label: {
                        Label("settings.accounts.title", systemImage: "server.rack")
                    }
                    NavigationLink {
                        ProfilesSettingsView()
                    } label: {
                        Label("profiles.title", systemImage: "person.crop.circle")
                    }
                }
            }

            Section {
                NavigationLink {
                    SettingsPlaybackView()
                } label: {
                    Label("settings.playback.title", systemImage: "play.rectangle")
                }

                NavigationLink {
                    SettingsPlayerView()
                } label: {
                    Label("settings.player.title", systemImage: "slider.horizontal.below.rectangle")
                }

                NavigationLink {
                    SettingsAudioView()
                } label: {
                    Label("settings.playback.audio.title", systemImage: "speaker.wave.2")
                }

                NavigationLink {
                    SettingsSubtitlesView()
                } label: {
                    Label("settings.playback.subtitles.title", systemImage: "captions.bubble")
                }

                NavigationLink {
                    SettingsAppearanceView()
                } label: {
                    Label("settings.appearance.title", systemImage: "paintbrush")
                }

                NavigationLink {
                    SettingsHomeNavigationView()
                } label: {
                    Label("settings.homeNavigation.title", systemImage: "rectangle.grid.2x2")
                }

                NavigationLink {
                    AccountPreferencesView()
                } label: {
                    Label("settings.accountPreferences.title", systemImage: "person.text.rectangle")
                }
            } footer: {
                if let profileName {
                    Text("settings.profileScope.footer \(profileName)")
                }
            }

            #if os(macOS)
                Section {
                    NavigationLink {
                        SettingsDownloadsView()
                    } label: {
                        Label("settings.downloads.title", systemImage: "arrow.down.circle")
                    }
                    NavigationLink {
                        SettingsStorageView()
                    } label: {
                        Label("settings.storage.title", systemImage: "internaldrive")
                    }
                    NavigationLink {
                        IntegrationsView()
                    } label: {
                        Label("settings.integrations.title", systemImage: "square.stack.3d.up")
                    }
                }
            #endif

            #if os(iOS)
                Section("settings.downloads.title") {
                    NavigationLink {
                        SettingsDownloadsView()
                    } label: {
                        Label("settings.downloads.manage", systemImage: "arrow.down.circle")
                    }

                    NavigationLink {
                        SettingsStorageView()
                    } label: {
                        Label("settings.storage.title", systemImage: "internaldrive")
                    }
                }

                Section("settings.integrations.title") {
                    NavigationLink {
                        IntegrationsView()
                    } label: {
                        Label("settings.integrations.manage", systemImage: "square.stack.3d.up")
                    }
                }
            #endif

            Section {
                NavigationLink {
                    SettingsPrivacyView()
                } label: {
                    Label("settings.privacy.title", systemImage: "hand.raised")
                }
            }

            Section {
                NavigationLink {
                    SettingsAboutView()
                } label: {
                    Label("settings.about.title", systemImage: "info.circle")
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
    }
}
