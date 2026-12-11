import SwiftUI

/// H2.2 Perform: Deck A column · full-height mixer · Deck B column · search panel.
struct PerformView: View {
    @Bindable var engine: Engine

    var body: some View {
        VStack(spacing: 0) {
            AppBar(engine: engine)
            HStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    column(engine.decks[0])
                    MixerView(engine: engine).frame(width: 312)
                    column(engine.decks[1])
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                SearchPanel(engine: engine)
            }
        }
        .background(Theme.canvas)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $engine.showSettings) { SettingsSheet(engine: engine) }
    }

    private func column(_ d: Deck) -> some View {
        VStack(spacing: 12) {
            DeckView(deck: d).fixedSize(horizontal: false, vertical: true)
            QueueView(deck: d, engine: engine)
        }
        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AppBar: View {
    @Bindable var engine: Engine

    var body: some View {
        HStack(spacing: 16) {
            Color.clear.frame(width: 64, height: 1)   // native traffic lights sit here
            (Text("You").foregroundColor(Theme.text) + Text("Mix").foregroundColor(Theme.accentA))
                .font(.system(size: 17, weight: .bold))
            HStack(spacing: 2) {
                Text("Perform").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 6))
                Text("Library").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .help("Library comes in a later build")
            }
            .padding(3)
            .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 8))
            Spacer()
            StatusPill(text: engine.midiName.map { _ in "DJC-4 connected" } ?? "DJC-4 not connected",
                       dot: engine.midiName == nil ? Theme.muted : Theme.ok)
            outputMenu
            Button { } label: {
                HStack(spacing: 6) { Circle().fill(Theme.text).frame(width: 8, height: 8); Text("Record (v2)") }
            }
            .buttonStyle(DSButtonStyle()).disabled(true).help("Recording is planned for v2")
            Button("Settings") { engine.showSettings = true }
                .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Theme.canvas)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var outputMenu: some View {
        Menu {
            Button("Show in a window") { engine.showOutputWindowed() }
            Divider()
            ForEach(NSScreen.screens, id: \.self) { s in
                Button("Full screen on \(s.localizedName)") { engine.showOutputFullScreen(s) }
            }
            Divider()
            Toggle("Standby (black)", isOn: $engine.standby)
        } label: {
            StatusPill(text: "Output · \(engine.outputLabel) · \(engine.standby ? "STANDBY" : (engine.outputFullScreen ? "LIVE" : "WINDOW"))",
                       dot: engine.standby ? Theme.muted : Theme.live)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
}

struct SettingsSheet: View {
    let engine: Engine
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var keySaved = KeychainStore.get(.apiKey) != nil
    @State private var clientSaved = KeychainStore.get(.clientID) != nil
    private var auth: GoogleAuth { GoogleAuth.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Settings · YouTube").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.text)

            group("Search API key", note: "Used for search and public playlists. Kept in your Mac’s Keychain and sent only to Google.") {
                HStack {
                    SecureField(keySaved ? "Key saved · paste a new one to replace it" : "YouTube Data API v3 key", text: $key)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") { KeychainStore.set(.apiKey, key); key = ""; keySaved = true; engine.search.run() }.disabled(key.isEmpty)
                    if keySaved { Button("Remove") { KeychainStore.set(.apiKey, nil); keySaved = false; engine.search.run() } }
                }
            }

            group("Google account (optional)", note: "Sign in to browse your own playlists and liked videos. Read-only access; YouMix never changes your YouTube account.") {
                VStack(alignment: .leading, spacing: 8) {
                    if auth.isSignedIn {
                        HStack {
                            Circle().fill(Theme.ok).frame(width: 8, height: 8)
                            Text(auth.accountName.map { "Signed in as \($0)" } ?? "Signed in").font(.system(size: 13)).foregroundStyle(Theme.text)
                            Spacer()
                            Button("Sign Out") { auth.signOut() }
                        }
                    } else {
                        HStack {
                            TextField(clientSaved ? "OAuth client ID saved" : "OAuth client ID (Desktop app)", text: $clientID).textFieldStyle(.roundedBorder)
                            SecureField(clientSaved ? "Client secret saved" : "Client secret", text: $clientSecret).textFieldStyle(.roundedBorder).frame(width: 170)
                            Button("Save") {
                                KeychainStore.set(.clientID, clientID); KeychainStore.set(.clientSecret, clientSecret)
                                clientID = ""; clientSecret = ""; clientSaved = KeychainStore.get(.clientID) != nil
                            }
                            .disabled(clientID.isEmpty)
                        }
                        HStack {
                            Button(auth.signingIn ? "Waiting for the browser…" : "Sign in with Google") { auth.signIn() }
                                .disabled(!clientSaved || auth.signingIn)
                            if clientSaved {
                                Button("Forget Client") { KeychainStore.set(.clientID, nil); KeychainStore.set(.clientSecret, nil); clientSaved = false }
                                    .buttonStyle(.plain).foregroundStyle(Theme.muted).font(.system(size: 12))
                            }
                        }
                    }
                    if let e = auth.lastError { Text(e).font(.system(size: 12)).foregroundStyle(Theme.live).fixedSize(horizontal: false, vertical: true) }
                }
            }

            DisclosureGroup("How to get a key and client (about 5 minutes)") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. In Google Cloud Console, create a project and enable **YouTube Data API v3**.")
                    Text("2. Credentials → Create credentials → **API key**. Restrict it to YouTube Data API v3, then paste it above.")
                    Text("3. For sign-in: OAuth consent screen → External, add yourself as a **test user**. Then Create credentials → **OAuth client ID** → *Desktop app*, and paste its ID and secret above.")
                    Button("Open Google Cloud Console") { NSWorkspace.shared.open(URL(string: "https://console.cloud.google.com/apis/library/youtube.googleapis.com")!) }
                        .padding(.top, 4)
                }
                .font(.system(size: 12)).foregroundStyle(Theme.muted).padding(.top, 6)
            }
            .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.text)

            HStack {
                Text("Today’s quota: \(Quota.shared.used.formatted()) of \(Quota.daily.formatted()) units · a search costs 100, a playlist page 2")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 600)
        .background(Theme.surface)
    }

    private func group<C: View>(_ title: String, note: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title)
            content()
            Text(note).font(.system(size: 11.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}
