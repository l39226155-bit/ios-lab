import Foundation
import JailbreakCore
import SwiftUI
import UniformTypeIdentifiers

struct PairingView: View {
    @StateObject private var controller = PairingController()
    @State private var isImporting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(controller.state.title)
                        .font(.title3.bold())
                    Text(controller.detail)
                        .font(.footnote)
                        .foregroundStyle(controller.isError ? Color.red : Color.secondary)
                    if let name = controller.fileName {
                        Text(name)
                            .font(.caption.monospaced())
                            .foregroundStyle(.tertiary)
                    }
                    if let notice = controller.notice {
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(Color.red)
                    }
                } header: {
                    Text("Status")
                }

                Section("Ablauf") {
                    ForEach(Array(PairingMode.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1).")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text(step)
                                .font(.caption)
                        }
                    }
                }

                Section {
                    Text(controller.hostRequirement)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Host")
                }

                Section {
                    TextEditor(text: $controller.text)
                        .frame(minHeight: 150)
                        .font(.caption.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    HStack {
                        Button("Prüfen") { controller.check() }
                            .disabled(controller.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Spacer()
                        Button("Datei wählen") { isImporting = true }
                    }
                } header: {
                    Text("Datei einfügen")
                } footer: {
                    Text("<UDID>.mobiledevicepairing, als XML, binär oder Base64.")
                }
            }
            .navigationTitle("Pairing")
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.propertyList, .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer {
                        if scoped { url.stopAccessingSecurityScopedResource() }
                    }
                    do {
                        controller.load(try Data(contentsOf: url), name: url.lastPathComponent)
                    } catch {
                        controller.fail("Datei nicht lesbar: \(error.localizedDescription)")
                    }
                case .failure(let error):
                    controller.fail("Auswahl fehlgeschlagen: \(error.localizedDescription)")
                }
            }
        }
    }
}
