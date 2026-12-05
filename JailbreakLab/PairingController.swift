import Combine
import Foundation
import JailbreakCore

/// The UDID out of the last accepted pairing file.
///
/// A sandboxed app cannot read the device UDID itself, so an imported
/// `*.mobiledevicepairing` is the only honest source for it. The pairing screen
/// writes it here; the install sheet fills its field from here.
enum PairingVault {
    private static let udidKey = "pairing.udid"
    private static let fileNameKey = "pairing.fileName"

    static var udid: String? { UserDefaults.standard.string(forKey: udidKey) }
    static var fileName: String? { UserDefaults.standard.string(forKey: fileNameKey) }

    /// Stored in the normalised form (`Install.normalizeUDID`), so the value
    /// matches the shape a provisioning profile lists.
    static func remember(_ record: PairingRecord, fileName: String?) {
        guard let normalized = Install.normalizeUDID(record.udid) else { return }
        UserDefaults.standard.set(normalized, forKey: udidKey)
        if let fileName {
            UserDefaults.standard.set(fileName, forKey: fileNameKey)
        }
    }
}

@MainActor
final class PairingController: ObservableObject {
    @Published private(set) var state: PairingState = .idle
    @Published var text: String = ""
    @Published private(set) var fileName: String?
    /// Trouble outside the file itself - unreadable URL, cancelled picker.
    @Published private(set) var notice: String?

    var detail: String {
        switch state {
        case .idle:                return "Noch keine Datei geprüft."
        case .awaitingHost:        return "Der Host erzeugt die Datei; diese App liest sie."
        case .imported(let record): return record.summary
        case .rejected(let problem): return problem.description
        }
    }

    var isError: Bool {
        if case .rejected = state { return true }
        return false
    }

    var hostRequirement: String { PairingMode.hostRequirement() }

    func check() {
        notice = nil
        switch PairingRecord.parse(text: text) {
        case .success(let record):
            state = .imported(record)
            PairingVault.remember(record, fileName: nil)
        case .failure(let problem):
            state = .rejected(problem)
        }
    }

    func load(_ data: Data, name: String) {
        fileName = name
        notice = nil
        switch PairingRecord.parse(data: data) {
        case .success(let record):
            state = .imported(record)
            PairingVault.remember(record, fileName: name)
        case .failure(let problem):
            state = .rejected(problem)
        }
    }

    func fail(_ reason: String) {
        notice = reason
    }
}
