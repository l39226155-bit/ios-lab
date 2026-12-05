import Foundation
import JailbreakCore
import Network
import UIKit

/// Serves the OTA manifest and the .ipa over loopback.
///
/// `itms-services` needs an http(s) URL for its manifest, and a sandboxed app
/// has no host to put files on, so the URLs point at the app's own listener on
/// 127.0.0.1. Nothing leaves the device.
///
/// The manifest is a few hundred bytes and stays in memory. The .ipa does not:
/// it is read from disk one chunk at a time, and the next chunk is only read
/// after the previous one has been handed to the connection, so a 300 MB file
/// costs a 256 KB buffer and not 300 MB.
final class OTAServer {
    enum ServerError: Error, CustomStringConvertible {
        case noPort
        case cancelled
        case missingFile

        var description: String {
            switch self {
            case .noPort: return "Der lokale Server hat keinen Port bekommen."
            case .cancelled: return "Der lokale Server wurde beendet."
            case .missingFile: return "Die IPA liegt nicht mehr im App-Ordner."
            }
        }
    }

    private struct Payload {
        let head: String
        let body: Body
    }

    private enum Body {
        case data(Data)
        case file(URL)
    }

    /// Big enough that syscall overhead disappears, small enough that the peak
    /// does not depend on the size of the app being installed.
    private static let chunkSize = 256 * 1024

    private let queue = DispatchQueue(label: "dev.local.jailbreaklab.ota")
    private var listener: NWListener?
    private var payloads: [String: Payload] = [:]
    private(set) var port: UInt16?

    /// Starts the listener and publishes the .ipa from its file. The manifest
    /// needs the port in its asset URL, so it is attached afterwards via
    /// `setManifest(_:)`.
    func start(ipa: URL) async throws -> UInt16 {
        if let port { return port }

        guard let values = try? ipa.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else {
            throw ServerError.missingFile
        }
        payloads["/app.ipa"] = Payload(
            head: OTAServer.head(type: "application/octet-stream", length: size),
            body: .file(ipa)
        )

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
        payloads["/manifest.plist"] = Payload(
            head: OTAServer.head(type: "application/xml", length: data.count),
            body: .data(data)
        )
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
            let request = OTAServer.requestLine(String(decoding: data, as: UTF8.self))
            guard let payload = self.payloads[request.path] else {
                self.send(
                    Payload(head: OTAServer.notFound, body: .data(Data())),
                    on: connection
                )
                return
            }
            if request.method == "HEAD" {
                // Headers only: Content-Length stays the real size, so a client
                // that asks first still learns how big the file is.
                self.send(Payload(head: payload.head, body: .data(Data())), on: connection)
            } else {
                self.send(payload, on: connection)
            }
        }
    }

    private func send(_ payload: Payload, on connection: NWConnection) {
        switch payload.body {
        case .data(let data):
            var response = Data(payload.head.utf8)
            response.append(data)
            connection.send(content: response, completion: .contentProcessed { [weak self] error in
                guard error == nil, let self else {
                    connection.cancel()
                    return
                }
                self.finish(connection)
            })
        case .file(let url):
            connection.send(content: Data(payload.head.utf8), completion: .contentProcessed { [weak self] error in
                guard error == nil, let self else {
                    connection.cancel()
                    return
                }
                self.stream(url, on: connection)
            })
        }
    }

    /// Half-closes the stream instead of tearing it down: `cancel()` straight
    /// after the last send can drop whatever the transport still holds, which
    /// would hand iOS a truncated .ipa.
    private func finish(_ connection: NWConnection) {
        connection.send(
            content: nil,
            contentContext: .defaultMessage,
            isComplete: true,
            completion: .contentProcessed { [weak self] _ in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, _, _ in
                    connection.cancel()
                }
                // If the peer never closes, the socket is not left dangling.
                self?.queue.asyncAfter(deadline: .now() + 30) { connection.cancel() }
            }
        )
    }

    /// One chunk in flight at a time. Waiting for `.contentProcessed` is what
    /// keeps this bounded: without it the whole file would be queued into the
    /// connection, which is the memory blow-up this replaced.
    private func stream(_ url: URL, on connection: NWConnection) {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            connection.cancel()
            return
        }

        func sendNext() {
            let chunk = try? handle.read(upToCount: OTAServer.chunkSize)
            guard let data = chunk ?? nil, !data.isEmpty else {
                try? handle.close()
                self.finish(connection)
                return
            }
            connection.send(content: data, completion: .contentProcessed { [weak self] error in
                guard error == nil, let self else {
                    try? handle.close()
                    connection.cancel()
                    return
                }
                self.queue.async { sendNext() }
            })
        }

        sendNext()
    }

    static func requestLine(_ request: String) -> (method: String, path: String) {
        let line = request.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? request
        let parts = line.split(separator: " ")
        guard parts.count >= 2 else { return ("GET", "") }
        let target = String(parts[1])
        let path = target.split(separator: "?").first.map(String.init) ?? target
        return (String(parts[0]).uppercased(), path)
    }

    private static let notFound =
        "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"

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
            // Only the size is touched here; the bytes stay in the file and are
            // streamed to the connection on demand.
            let port = try await server.start(ipa: fileURL)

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
