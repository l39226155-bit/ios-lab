import Foundation
import JailbreakCore
import SwiftUI

/// Asks for the one thing the app cannot read itself - the device UDID - and
/// refuses to offer an install the profile does not cover.
struct InstallSheet: View {
    let item: LibraryItem
    let fileURL: URL

    @StateObject private var controller = InstallController()
    /// Prefilled from the pairing file the user already imported; still
    /// editable, because a different record may describe a different device.
    @State private var udid = PairingVault.udid ?? ""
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
                    if let source = PairingVault.fileName, udid == PairingVault.udid {
                        Text("Aus \(source) übernommen, mit demselben Wert wie im Profil.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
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
                    Text("Die UDID kommt aus der zuletzt im Reiter Pairing geprüften .mobiledevicepairing. Eine Sandbox-App kann sie nicht selbst lesen - ohne diese Datei bleibt nur eintippen.")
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
                    Text("Der Aufruf geht als itms-services an iOS; Manifest und IPA liefert diese App über 127.0.0.1 aus. Signiert wird hier nichts. Erwarte keinen Dialog: für ein Loopback-Manifest verlangt iOS 18+ Entitlements, die dieses Profil nicht hat — die Vorprüfung oben ist der Teil, der verlässlich stimmt.")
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
