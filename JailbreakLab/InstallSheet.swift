import Foundation
import JailbreakCore
import SwiftUI

/// Asks for the one thing the app cannot read itself - the device UDID - and
/// refuses to offer an install the profile does not cover.
struct InstallSheet: View {
    let item: LibraryItem
    let fileURL: URL

    @StateObject private var controller = InstallController()
    @State private var udid = ""
    @Environment(\.dismiss) private var dismiss

    private var verdict: InstallVerdict {
        item.installVerdict(udid: udid.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        AppIcon(seed: item.bundleIdentifier, symbol: "shippingbox.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.headline)
                            Text("\(item.version) · \(item.build)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.bundleIdentifier)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 8)
                        Pill(
                            text: License.badge(for: item.licenseState),
                            tint: item.licenseState.isExpired ? .red : .accentColor
                        )
                    }
                } header: {
                    Text("App")
                }

                Section {
                    TextField("00008030-001A2C3D4E5F6071", text: $udid)
                        .font(.caption.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: verdict.isReady ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(verdict.isReady ? Color.green : Color.secondary)
                        Text(verdict.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Dieses Gerät")
                } footer: {
                    Text("Eine Sandbox-App kann die UDID nicht selbst lesen. Sie steht in der .mobiledevicepairing (Reiter Pairing) oder dort, wo diese IPA signiert wurde.")
                        .font(.caption2)
                }

                Section {
                    Button("Installieren") {
                        Task { await controller.install(item: item, fileURL: fileURL) }
                    }
                    .disabled(!verdict.isReady || controller.isWorking)
                    if controller.isWorking {
                        ProgressView()
                    }
                    if let status = controller.status {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(controller.statusIsError ? Color.red : Color.secondary)
                    }
                } header: {
                    Text("Installation")
                } footer: {
                    Text("Der Aufruf geht als itms-services an iOS; Manifest und IPA liefert diese App über 127.0.0.1 aus, weil eine Sandbox sonst nichts erreichbar hosten kann. Signiert wird hier nichts.")
                        .font(.caption2)
                }
            }
            .navigationTitle("Installieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fertig") { dismiss() }
                }
            }
            .onDisappear { controller.stop() }
        }
    }
}
