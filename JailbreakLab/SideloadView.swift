import Foundation
import JailbreakCore
import SwiftUI
import UniformTypeIdentifiers

/// Laid out like the App Store's app list: rounded icon, name over subtitle,
/// one pill on the right. The pill is the only deliberate difference - where the
/// App Store offers "LADEN", a library entry shows the days left in its signing
/// profile. Adding a file moved to the button top left, like an upload.
struct SideloadView: View {
    @StateObject private var store = SideloadStore()
    @State private var isPickingFile = false
    @State private var repositoryURL = ""
    @State private var installTarget: LibraryItem?

    var body: some View {
        NavigationStack {
            List {
                if let status = store.status {
                    Section {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(store.statusIsError ? Color.red : Color.secondary)
                    }
                }

                librarySection
                repositoryAppsSection
                sourceSection
                capabilitySection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Sideload X")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isPickingFile = true
                    } label: {
                        Image(systemName: "arrow.up.circle")
                            .font(.title3)
                    }
                    .accessibilityLabel("IPA hinzufügen")
                    .disabled(store.isWorking)
                }
                if store.isWorking {
                    ToolbarItem(placement: .topBarTrailing) { ProgressView() }
                }
            }
            .fileImporter(
                isPresented: $isPickingFile,
                allowedContentTypes: [.data],
                allowsMultipleSelection: false
            ) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                Task { await store.importIPA(from: url) }
            }
            .sheet(item: $installTarget) { item in
                InstallSheet(item: item, fileURL: store.fileURL(for: item))
            }
        }
    }

    // MARK: - My apps

    @ViewBuilder
    private var librarySection: some View {
        Section {
            if store.library.isEmpty {
                EmptyLibraryCard { isPickingFile = true }
            } else {
                ForEach(store.library) { item in
                    Button {
                        installTarget = item
                    } label: {
                        LibraryAppRow(item: item)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Löschen", role: .destructive) { store.remove(item) }
                    }
                    .contextMenu {
                        Button("Installieren…") { installTarget = item }
                        Button("Löschen", role: .destructive) { store.remove(item) }
                    }
                }
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text("Meine Apps")
                    .font(.title3.bold())
                    .textCase(nil)
                Spacer()
                if !store.library.isEmpty {
                    Text("\(store.library.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                }
            }
        } footer: {
            Text("Die Tage stammen aus embedded.mobileprovision in der IPA. Fehlt das Profil, ist die Datei unsigniert und hat kein Ablaufdatum - dann steht dort UNSIGNIERT.")
                .font(.caption2)
        }
    }

    // MARK: - Repository apps

    @ViewBuilder
    private var repositoryAppsSection: some View {
        if !store.repositoryApps.isEmpty {
            Section {
                ForEach(store.repositoryApps) { app in
                    HStack(spacing: 12) {
                        AppIcon(seed: app.bundleIdentifier, symbol: "shippingbox.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(app.version)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("LADEN") {
                            Task { await store.download(app) }
                        }
                        .buttonStyle(PillButtonStyle())
                        .disabled(store.isWorking)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Aus Quellen")
                    .font(.title3.bold())
                    .textCase(nil)
            } footer: {
                Text("Noch nicht heruntergeladen, deshalb kein Datum: das Ablaufdatum steht erst in der Datei, die hier landet.")
                    .font(.caption2)
            }
        }
    }

    // MARK: - Sources

    @ViewBuilder
    private var sourceSection: some View {
        Section {
            TextField("https://apps.example.com/repo.json", text: $repositoryURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(.caption.monospaced())
            HStack {
                Button("Hinzufügen") {
                    let text = repositoryURL
                    repositoryURL = ""
                    Task { await store.addSource(text) }
                }
                .disabled(repositoryURL.trimmingCharacters(in: .whitespaces).isEmpty)
                Spacer()
                Button("Aktualisieren") {
                    Task { await store.refreshSources() }
                }
                .disabled(store.sources.isEmpty)
            }

            ForEach(store.sources) { source in
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name).font(.subheadline)
                    Text(source.urlString)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Entfernen", role: .destructive) {
                        Task { await store.removeSource(source) }
                    }
                }
            }
        } header: {
            Text("Quellen")
                .font(.title3.bold())
                .textCase(nil)
        } footer: {
            Text("Nur HTTPS. Die JSON-Datei wird geprüft, bevor eine App daraus erscheint.")
                .font(.caption2)
        }
    }

    // MARK: - Honest boundary

    @ViewBuilder
    private var capabilitySection: some View {
        Section {
            CapabilityRow(
                title: "IPA lesen und Ablaufdatum zeigen",
                works: true,
                detail: "ZIP, Payload, Info.plist, Bundle Identifier, Version, Größe, embedded.mobileprovision."
            )
            CapabilityRow(
                title: "Repositories und Downloads",
                works: true,
                detail: "HTTPS-Quellen, JSON-Prüfung, Download in die Bibliothek."
            )
            CapabilityRow(
                title: "Installierbarkeit prüfen",
                works: true,
                detail: "Profil, Ablauf, Zuordnung zur Bundle ID und UDID werden vor der Installation geprüft. Das läuft wirklich."
            )
            CapabilityRow(
                title: "IPA per itms-services installieren",
                works: false,
                detail: "Die Vorprüfung läuft, die Installation selbst aber nicht: auf iOS 18+ braucht ein Loopback-Manifest Associated Domains, Custom Network Protocol und Network Extensions im Profil; veröffentlichte Signer lösen das mit diesen Entitlements oder einem externen HTTPS-Manifest."
            )
            CapabilityRow(
                title: "Signieren mit Apple-ID",
                works: false,
                detail: "Braucht Anisette-Daten, ein Zertifikat über die Developer-API und einen Codesign-Lauf im Prozess. Anisette gibt Apple nur an echte Macs und iOS-Geräte, und codesign fehlt in der Sandbox."
            )
            CapabilityRow(
                title: "Unsignierte IPA installieren",
                works: false,
                detail: "iOS nimmt kein unsigniertes Bundle an. Dafür bräuchte es installd/AFC mit Pairing-Datensatz und einen Jailbreak."
            )
        } header: {
            Text("Was diese App kann")
                .font(.title3.bold())
                .textCase(nil)
        } footer: {
            Text("Die beiden oberen Zeilen laufen wirklich. Die unteren sind der Grund, warum eine IPA hier liegen bleibt, statt zu starten.")
                .font(.caption2)
        }
    }
}

// MARK: - App Store style building blocks

/// Rounded bundle icon. The gradient is derived from the bundle identifier with
/// a plain scalar sum, not `hashValue`, which is randomised per process and
/// would repaint every icon on each launch.
struct AppIcon: View {
    let seed: String
    let symbol: String

    private var hue: Double {
        let sum = seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Double(sum) / 360
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(hue: hue, saturation: 0.55, brightness: 0.95),
                        Color(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.72, brightness: 0.68),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 62, height: 62)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
            )
            .accessibilityHidden(true)
    }
}

/// The countdown capsule that sits where the App Store puts "LADEN".
struct Pill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color(.tertiarySystemFill)))
            .accessibilityLabel(text.lowercased())
    }
}

private struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color(.tertiarySystemFill)))
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

private struct LibraryAppRow: View {
    let item: LibraryItem

    private var state: LicenseState { item.licenseState }

    private var tint: Color {
        switch state {
        case .unsigned: return .secondary
        case .expired: return .red
        case .active: return .accentColor
        }
    }

    /// The date itself, so the countdown is checkable instead of just believed.
    private var expiryDetail: String? {
        guard let expiresAt = item.expiresAt else { return nil }
        let date = expiresAt.formatted(date: .abbreviated, time: .omitted)
        if let team = item.teamName, !team.isEmpty {
            return "Signiert bis \(date) · \(team)"
        }
        return "Signiert bis \(date)"
    }

    var body: some View {
        HStack(spacing: 12) {
            AppIcon(seed: item.bundleIdentifier, symbol: "shippingbox.fill")
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(item.version) · \(item.bundleIdentifier)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let expiryDetail {
                    Text(expiryDetail)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Pill(text: License.badge(for: state), tint: tint)
        }
        .padding(.vertical, 2)
    }
}

private struct EmptyLibraryCard: View {
    let action: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.down.app")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
            Text("Noch keine App")
                .font(.headline)
            Text("Oben links eine IPA auswählen.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("IPA hinzufügen", action: action)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

private struct CapabilityRow: View {
    let title: String
    let works: Bool
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: works ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(works ? .green : .secondary)
                Text(title).font(.subheadline)
            }
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
