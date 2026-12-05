import Combine
import Foundation
import JailbreakCore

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
        case .success(let record):  state = .imported(record)
        case .failure(let problem): state = .rejected(problem)
        }
    }

    func load(_ data: Data, name: String) {
        fileName = name
        notice = nil
        switch PairingRecord.parse(data: data) {
        case .success(let record):  state = .imported(record)
        case .failure(let problem): state = .rejected(problem)
        }
    }

    func fail(_ reason: String) {
        notice = reason
    }
}
