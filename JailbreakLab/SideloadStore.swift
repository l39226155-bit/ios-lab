import Combine
import Foundation
import JailbreakCore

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
    /// From `embedded.mobileprovision`. nil means the file carries no profile,
    /// which is not "never expires" but "nothing signed it".
    var expiresAt: Date?
    var teamName: String?
    /// Needed to answer "would iOS install this here?" before asking iOS, and
    /// to prove the profile was issued for this bundle.
    var provisionedDevices: [String]?
    var provisionsAllDevices: Bool?
    var applicationIdentifier: String?
    var teamIdentifier: String?
    /// nil in a library file written before the profile was read at all, so an
    /// older entry gets checked once instead of showing a wrong badge forever.
    var signatureChecked: Bool?

    var licenseState: LicenseState {
        License.state(until: expiresAt, now: Date())
    }

    /// Rebuilt from the stored fields so the decision itself stays in one place,
    /// the tested one in the package.
    var provisionedProfile: ProvisioningProfile? {
        guard let expiresAt else { return nil }
        return ProvisioningProfile(
            expirationDate: expiresAt,
            teamName: teamName,
            teamIdentifier: teamIdentifier,
            provisionedDevices: provisionedDevices,
            provisionsAllDevices: provisionsAllDevices ?? false,
            applicationIdentifier: applicationIdentifier
        )
    }

    func installVerdict(udid: String?, now: Date = Date()) -> InstallVerdict {
        Install.verdict(
            profile: provisionedProfile,
            bundleIdentifier: bundleIdentifier,
            udid: udid,
            now: now
        )
    }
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

    /// What an .ipa says about itself, plus what signed it.
    private struct Inspection {
        let metadata: IPAMetadata
        let signature: ProvisioningProfile?
    }

    init() {
        load()
        Task { await checkMissingSignatures() }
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
            switch inspect(data) {
            case .failure(let problem):
                report(problem.description, isError: true)
            case .success(let inspection):
                try fileManager.createDirectory(
                    at: libraryDirectory, withIntermediateDirectories: true
                )
                let destination = libraryDirectory.appendingPathComponent(uniqueName(for: url.lastPathComponent))
                try data.write(to: destination, options: .atomic)

                library.append(item(fileName: destination.lastPathComponent, inspection: inspection, bytes: data.count))
                save()
                report("\(inspection.metadata.name) \(inspection.metadata.version) importiert.", isError: false)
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
            switch inspect(data) {
            case .failure(let problem):
                report("\(app.name): \(problem.description)", isError: true)
            case .success(let inspection):
                try fileManager.createDirectory(
                    at: libraryDirectory, withIntermediateDirectories: true
                )
                let name = uniqueName(for: "\(inspection.metadata.name)-\(inspection.metadata.version).ipa")
                try data.write(to: libraryDirectory.appendingPathComponent(name), options: .atomic)
                library.append(item(fileName: name, inspection: inspection, bytes: data.count))
                save()
                report("\(inspection.metadata.name) \(inspection.metadata.version) geladen.", isError: false)
            }
        } catch {
            report("Download fehlgeschlagen: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Internals

    private func item(fileName: String, inspection: Inspection, bytes: Int) -> LibraryItem {
        LibraryItem(
            id: UUID(),
            fileName: fileName,
            name: inspection.metadata.name,
            bundleIdentifier: inspection.metadata.bundleIdentifier,
            version: inspection.metadata.version,
            build: inspection.metadata.build,
            bytes: bytes,
            importedAt: Date(),
            expiresAt: inspection.signature?.expirationDate,
            teamName: inspection.signature?.teamName,
            provisionedDevices: inspection.signature?.provisionedDevices,
            provisionsAllDevices: inspection.signature?.provisionsAllDevices,
            applicationIdentifier: inspection.signature?.applicationIdentifier,
            teamIdentifier: inspection.signature?.teamIdentifier,
            signatureChecked: true
        )
    }

    func fileURL(for item: LibraryItem) -> URL {
        libraryDirectory.appendingPathComponent(item.fileName)
    }

    /// Reads the profile out of an already stored file. Entries from before the
    /// profile was read at all are checked once, so a signed .ipa never keeps a
    /// wrong UNSIGNIERT badge.
    private func checkMissingSignatures() async {
        var changed = false
        for index in library.indices where library[index].signatureChecked != true {
            let url = libraryDirectory.appendingPathComponent(library[index].fileName)
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                  case .success(let inspection) = inspect(data) else {
                library[index].signatureChecked = true
                changed = true
                continue
            }
            library[index].expiresAt = inspection.signature?.expirationDate
            library[index].teamName = inspection.signature?.teamName
            library[index].provisionedDevices = inspection.signature?.provisionedDevices
            library[index].provisionsAllDevices = inspection.signature?.provisionsAllDevices
            library[index].applicationIdentifier = inspection.signature?.applicationIdentifier
            library[index].teamIdentifier = inspection.signature?.teamIdentifier
            library[index].signatureChecked = true
            changed = true
        }
        if changed { save() }
    }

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

    private func inspect(_ data: Data) -> Result<Inspection, IPAProblem> {
        do {
            let archive = try ZipArchive(data: data)
            let inflate: (Data, Int) -> Data? = { compressed, size in
                Inflate.rawDeflate(compressed, expectedSize: size)
            }
            switch IPA.read(archive, bytes: data.count, inflate: inflate) {
            case .failure(let problem):
                return .failure(problem)
            case .success(let metadata):
                return .success(
                    Inspection(metadata: metadata, signature: IPA.signature(archive, inflate: inflate))
                )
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
