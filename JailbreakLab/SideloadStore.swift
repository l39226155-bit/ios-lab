import Combine
import Compression
import Foundation
import JailbreakCore

/// Raw deflate as stored in a ZIP entry. Apple's libcompression takes the
/// headerless stream that ZIP uses, which is why no zlib wrapper is needed.
enum Inflate {
    static func rawDeflate(_ data: Data, expectedSize: Int) -> Data? {
        guard expectedSize > 0 else { return Data() }
        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { destination -> Int in
            guard let target = destination.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return data.withUnsafeBytes { source -> Int in
                guard let input = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    target, expectedSize, input, data.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        guard written == expectedSize else { return nil }
        return output
    }
}

/// An IPA the user has in this app's own storage.
struct LibraryItem: Identifiable, Codable, Equatable {
    let id: UUID
    let fileName: String
    let name: String
    let bundleIdentifier: String
    let version: String
    let build: String
    let bytes: Int
    let importedAt: Date
}

struct SourceRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let urlString: String
    let name: String
    let addedAt: Date
}

@MainActor
final class SideloadStore: ObservableObject {
    @Published private(set) var library: [LibraryItem] = []
    @Published private(set) var sources: [SourceRecord] = []
    @Published private(set) var repositoryApps: [RepositoryApp] = []
    @Published private(set) var status: String?
    @Published private(set) var statusIsError = false
    @Published private(set) var isWorking = false

    private let fileManager = FileManager.default

    private var documents: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var libraryDirectory: URL {
        documents.appendingPathComponent("Library", isDirectory: true)
    }
    private var libraryIndex: URL { documents.appendingPathComponent("library.json") }
    private var sourceIndex: URL { documents.appendingPathComponent("sources.json") }

    init() {
        load()
    }

    // MARK: - Import

    /// Copies the file into the app container first, then reads its metadata
    /// from that copy. The picked URL is security-scoped and may stop being
    /// readable at any moment.
    func importIPA(from url: URL) async {
        isWorking = true
        defer { isWorking = false }

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            switch metadata(for: data) {
            case .failure(let problem):
                report(problem.description, isError: true)
            case .success(let metadata):
                try fileManager.createDirectory(
                    at: libraryDirectory, withIntermediateDirectories: true
                )
                let destination = libraryDirectory.appendingPathComponent(uniqueName(for: url.lastPathComponent))
                try data.write(to: destination, options: .atomic)

                let item = LibraryItem(
                    id: UUID(),
                    fileName: destination.lastPathComponent,
                    name: metadata.name,
                    bundleIdentifier: metadata.bundleIdentifier,
                    version: metadata.version,
                    build: metadata.build,
                    bytes: metadata.bytes,
                    importedAt: Date()
                )
                library.append(item)
                save()
                report("\(item.name) \(item.version) importiert.", isError: false)
            }
        } catch {
            report("Datei nicht lesbar: \(error.localizedDescription)", isError: true)
        }
    }

    func remove(_ item: LibraryItem) {
        let file = libraryDirectory.appendingPathComponent(item.fileName)
        try? fileManager.removeItem(at: file)
        library.removeAll { $0.id == item.id }
        save()
    }

    // MARK: - Repositories

    func addSource(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = Repository.validateSourceURL(trimmed) {
            report(problem.description, isError: true)
            return
        }
        guard sources.count < 20 else {
            report("Mehr als 20 Quellen werden nicht geladen.", isError: true)
            return
        }
        isWorking = true
        defer { isWorking = false }

        switch await fetchSource(trimmed) {
        case .failure(let problem):
            report(problem.description, isError: true)
        case .success(let source):
            sources.append(
                SourceRecord(id: UUID(), urlString: trimmed, name: source.name, addedAt: Date())
            )
            merge(source.apps)
            save()
            report("\(source.name): \(source.apps.count) Apps.", isError: false)
        }
    }

    func refreshSources() async {
        isWorking = true
        defer { isWorking = false }
        var bundle: [RepositoryApp] = []
        var failures: [String] = []
        for source in sources {
            switch await fetchSource(source.urlString) {
            case .success(let parsed): bundle.append(contentsOf: parsed.apps)
            case .failure(let problem): failures.append("\(source.name): \(problem.description)")
            }
        }
        repositoryApps = bundle
        if failures.isEmpty {
            report("\(bundle.count) Apps aus \(sources.count) Quellen.", isError: false)
        } else {
            report(failures.joined(separator: "\n"), isError: true)
        }
    }

    func removeSource(_ record: SourceRecord) async {
        sources.removeAll { $0.id == record.id }
        save()
        await refreshSources()
    }

    /// Downloads straight into the library. The bytes are checked as an IPA
    /// before they are kept, so a 404 page never becomes a library entry.
    func download(_ app: RepositoryApp) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: app.downloadURL)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                report("HTTP \(http.statusCode) für \(app.downloadURL.absoluteString)", isError: true)
                return
            }
            switch metadata(for: data) {
            case .failure(let problem):
                report("\(app.name): \(problem.description)", isError: true)
            case .success(let metadata):
                try fileManager.createDirectory(
                    at: libraryDirectory, withIntermediateDirectories: true
                )
                let name = uniqueName(for: "\(metadata.name)-\(metadata.version).ipa")
                try data.write(to: libraryDirectory.appendingPathComponent(name), options: .atomic)
                library.append(
                    LibraryItem(
                        id: UUID(),
                        fileName: name,
                        name: metadata.name,
                        bundleIdentifier: metadata.bundleIdentifier,
                        version: metadata.version,
                        build: metadata.build,
                        bytes: data.count,
                        importedAt: Date()
                    )
                )
                save()
                report("\(metadata.name) \(metadata.version) geladen.", isError: false)
            }
        } catch {
            report("Download fehlgeschlagen: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Internals

    private func fetchSource(_ urlString: String) async -> Result<RepositorySource, RepositoryProblem> {
        guard let url = URL(string: urlString) else { return .failure(.notHTTPS(urlString)) }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                return .failure(.invalidJSON("HTTP \(http.statusCode)"))
            }
            return Repository.parse(data, sourceURL: url)
        } catch {
            return .failure(.invalidJSON(error.localizedDescription))
        }
    }

    private func metadata(for data: Data) -> Result<IPAMetadata, IPAProblem> {
        do {
            let archive = try ZipArchive(data: data)
            return IPA.read(archive, bytes: data.count) { compressed, size in
                Inflate.rawDeflate(compressed, expectedSize: size)
            }
        } catch let problem as ZipProblem {
            return .failure(problem == .notAZIP ? .notAZIP : .unreadableInfoPlist)
        } catch {
            return .failure(.notAZIP)
        }
    }

    private func uniqueName(for name: String) -> String {
        let existing = Set(library.map(\.fileName))
        guard existing.contains(name) else { return name }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var index = 2
        while existing.contains("\(base)-\(index).\(ext)") { index += 1 }
        return "\(base)-\(index).\(ext)"
    }

    /// Adds to what is already listed and drops duplicates by id, so adding a
    /// second source does not clear the first source's apps.
    private func merge(_ apps: [RepositoryApp]) {
        var seen = Set(repositoryApps.map(\.id))
        for app in apps where seen.insert(app.id).inserted {
            repositoryApps.append(app)
        }
    }

    private func report(_ text: String, isError: Bool) {
        status = text
        statusIsError = isError
    }

    private func load() {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: libraryIndex),
           let stored = try? decoder.decode([LibraryItem].self, from: data) {
            library = stored
        }
        if let data = try? Data(contentsOf: sourceIndex),
           let stored = try? decoder.decode([SourceRecord].self, from: data) {
            sources = stored
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(library) {
            try? data.write(to: libraryIndex, options: .atomic)
        }
        if let data = try? encoder.encode(sources) {
            try? data.write(to: sourceIndex, options: .atomic)
        }
    }
}
