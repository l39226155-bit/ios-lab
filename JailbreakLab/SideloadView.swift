import Foundation
import JailbreakCore
import SwiftUI
import UniformTypeIdentifiers

struct SideloadView: View {
    /// Not named `Section`: SwiftUI already has one, and shadowing it would
    /// break every `Section { } header: { }` below.
    private enum Pane: String, CaseIterable {
        case store = "Store"
        case importIPA = "Import"
        case myApps = "Meine Apps"
    }

    @StateObject private var store = SideloadStore()
    @State private var pane: Pane = .store
    @State private var repositoryURL = ""
    @State private var isPickingFile = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Bereich", selection: $pane) {
                        ForEach(Pane.allCases, id: \.self) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }

                if let status = store.status {
                    Section {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(store.statusIsError ? Color.red : Color.secondary)
                    }
                }

                switch pane {
                case .store:      storeSection
                case .importIPA:  importSection
                case .myApps:     myAppsSection
                }

                capabilitySection
            }
            .navigationTitle("Sideload X")
            .toolbar {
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
        }
    }

    // MARK: - Store

    @ViewBuilder
    private var storeSection: some View {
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
        } header: {
            Text("Quelle")
        } footer: {
            Text("Nur HTTPS. Die JSON-Datei wird geprüft, bevor eine App daraus erscheint.")
        }

        if !store.sources.isEmpty {
            Section("Quellen") {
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
            }
        }

        Section("Apps") {
            if store.repositoryApps.isEmpty {
                Text("Noch keine Apps geladen. Quelle hinzufügen und aktualisieren.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.repositoryApps) { app in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(app.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(app.version)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Text(app.bundleIdentifier)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                    if !app.detail.isEmpty {
                        Text(app.detail).font(.caption2).foregroundStyle(.secondary)
                    }
                    Button("IPA laden") {
                        Task { await store.download(app) }
                    }
                    .font(.caption)
                }
            }
        }
    }

    // MARK: - Import

    @ViewBuilder
    private var importSection: some View {
        Section {
            Button("IPA-Datei wählen") { isPickingFile = true }
            Text("Die Datei wird in den App-Ordner kopiert und dort gelesen: ZIP-Struktur, Payload, Info.plist, Bundle Identifier, Version.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("Datei")
        }

        if store.library.isEmpty {
            Section {
                Text("Noch keine IPA importiert.").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Section("Bibliothek (\(store.library.count))") {
                ForEach(store.library) { item in
                    LibraryRow(item: item)
                        .swipeActions {
                            Button("Löschen", role: .destructive) { store.remove(item) }
                        }
                }
            }
        }
    }

    // MARK: - My Apps

    @ViewBuilder
    private var myAppsSection: some View {
        if store.library.isEmpty {
            Section {
                Text("Keine Apps in der Bibliothek.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                ForEach(store.library) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        LibraryRow(item: item)
                        Text("Signatur: keine · Installation: nicht möglich")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("\(store.library.count) Apps")
            } footer: {
                Text("Version und Bundle Identifier stehen hier, weil sie aus der IPA gelesen wurden. Ablaufdatum gibt es keines, weil in dieser App nichts signiert ist.")
            }
        }
    }

    // MARK: - Honest boundary

    @ViewBuilder
    private var capabilitySection: some View {
        Section {
            CapabilityRow(
                title: "IPA importieren und lesen",
                works: true,
                detail: "ZIP, Payload, Info.plist, Bundle Identifier, Version, Größe."
            )
            CapabilityRow(
                title: "Repositories und Downloads",
                works: true,
                detail: "HTTPS-Quellen, JSON-Prüfung, Download in die Bibliothek."
            )
            CapabilityRow(
                title: "Signieren mit Apple-ID",
                works: false,
                detail: "Braucht den Anisette-/Developer-API-Weg und ein Zertifikat; eine Sandbox-App bekommt beides nicht ohne Host."
            )
            CapabilityRow(
                title: "Installieren einer IPA",
                works: false,
                detail: "iOS installiert fremde Bundles nur über installd/AFC mit Pairing-Datensatz. Ohne Jailbreak und ohne Host gibt es diesen Kanal nicht."
            )
        } header: {
            Text("Was diese App kann")
        } footer: {
            Text("Die beiden oberen Zeilen laufen wirklich. Die unteren sind der Grund, warum eine IPA hier liegen bleibt, statt zu starten.")
        }
    }
}

private struct LibraryRow: View {
    let item: LibraryItem

    private var size: String {
        ByteCountFormatter.string(fromByteCount: Int64(item.bytes), countStyle: .file)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(item.name).font(.subheadline.weight(.semibold))
                Spacer()
                Text(item.version)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Text(item.bundleIdentifier)
                .font(.caption2.monospaced())
                .foregroundStyle(.tertiary)
            Text("\(size) · Build \(item.build)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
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
