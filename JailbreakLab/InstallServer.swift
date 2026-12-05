import Foundation
import JailbreakCore
import Network
import UIKit

/// Serves the OTA manifest and the .ipa over loopback.
///
/// `itms-services` needs an http(s) URL for its manifest, and a sandboxed app
/// has no host to put files on, so the URLs point at the app's own listener on
/// 127.0.0.1. Nothing leaves the device.
final class OTAServer {
    enum ServerError: Error, CustomStringConvertible {
        case noPort
        case cancelled

        var description: String {
            switch self {
            case .noPort: return "Der lokale Server hat keinen Port bekommen."
            case .cancelled: return "Der lokale Server wurde beendet."
            }
        }
    }

    private let queue = DispatchQueue(label: "dev.local.jailbreaklab.ota")
    private var listener: NWListener?
    private var payloads: [String: (head: String, body: Data)] = [:]
    private(set) var port: UInt16?

    /// Starts the listener and publishes the .ipa. The manifest needs the port
    /// in its asset URL, so it is attached afterwards via `setManifest(_:)`.
    func start(ipa: Data) async throws -> UInt16 {
        if let port { return port }

        payloads["/app.ipa"] = (OTAServer.head(type: "application/octet-stream", length: ipa.count), ipa)

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener

        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let lock = NSLock()
            var finished = false
            func finish(_ result: Result<UInt16, Error>) {
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                continuation.resume(with: result)
            }

            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard let raw = listener.port?.rawValue else {
                        finish(.failure(ServerError.noPort))
                        return
                    }
                    finish(.success(raw))
                case .failed(let error):
                    finish(.failure(error))
                case .cancelled:
                    finish(.failure(ServerError.cancelled))
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: self.queue)
        }

        self.port = port
        return port
    }

    func setManifest(_ data: Data) {
        payloads["/manifest.plist"] = (OTAServer.head(type: "application/xml", length: data.count), data)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        payloads = [:]
        port = nil
    }

    // MARK: - HTTP

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { [weak self] data, _, _, _ in
            guard let self, let data, !data.isEmpty else {
                connection.cancel()
                return
            }
            let path = OTAServer.requestPath(String(decoding: data, as: UTF8.self))
            let (head, body) = self.payloads[path]
                ?? ("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", Data())
            var response = Data(head.utf8)
            response.append(body)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    static func requestPath(_ request: String) -> String {
        let line = request.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? request
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return "" }
        let target = String(parts[1])
        return target.split(separator: "?").first.map(String.init) ?? target
    }

    private static func head(type: String, length: Int) -> String {
        "HTTP/1.1 200 OK\r\n"
            + "Content-Type: \(type)\r\n"
            + "Content-Length: \(length)\r\n"
            + "Accept-Ranges: none\r\n"
            + "Connection: close\r\n\r\n"
    }
}

/// Drives the OTA install and reports only what iOS did with the request.
@MainActor
final class InstallController: ObservableObject {
    @Published private(set) var status: String?
    @Published private(set) var statusIsError = false
    @Published private(set) var isWorking = false

    private let server = OTAServer()

    func stop() {
        server.stop()
    }

    func install(item: LibraryItem, fileURL: URL) async {
        isWorking = true
        status = nil
        statusIsError = false
        defer { isWorking = false }

        do {
            let ipa = try Data(contentsOf: fileURL, options: .mappedIfSafe)
            let port = try await server.start(ipa: ipa)

            guard let ipaURL = URL(string: "http://127.0.0.1:\(port)/app.ipa"),
                  let manifest = OTAManifest.make(
                      ipaURL: ipaURL,
                      bundleIdentifier: item.bundleIdentifier,
                      version: item.version,
                      title: item.name
                  ) else {
                status = "Manifest konnte nicht gebaut werden."
                statusIsError = true
                return
            }
            server.setManifest(manifest)

            let manifestURL = "http://127.0.0.1:\(port)/manifest.plist"
            guard let encoded = manifestURL.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                  let installURL = URL(string: "itms-services://?action=download-manifest&url=\(encoded)") else {
                status = "Installations-URL konnte nicht gebaut werden."
                statusIsError = true
                return
            }

            let accepted = await UIApplication.shared.open(installURL)
            if accepted {
                status = "iOS hat den Installationsaufruf angenommen. Erscheint kein Dialog, hat iOS das Manifest von 127.0.0.1 verworfen - dann braucht dieser Weg eine erreichbare URL."
            } else {
                status = "iOS hat den Aufruf abgelehnt (open lieferte false)."
                statusIsError = true
            }
        } catch {
            status = "Lokaler Server nicht gestartet: \(error.localizedDescription)"
            statusIsError = true
        }
    }
}
