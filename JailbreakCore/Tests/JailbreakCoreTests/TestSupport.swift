import JailbreakCore

/// A filesystem that can be pointed at any imaginary device, shared by every
/// test that needs one instead of copied per file.
struct FakeFileSystem: FileSystemProbe {
    let existing: Set<String>

    init(_ existing: [String]) {
        self.existing = Set(existing)
    }

    func exists(atPath path: String) -> Bool {
        existing.contains(path)
    }
}
