import Foundation

// Compile with ios/iDE/TrackedFileLookup.swift. No simulator, credentials, or network required.
@main
enum TrackedFileLookupTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let dist = root.appendingPathComponent("dist", isDirectory: true)
        try fm.createDirectory(at: dist, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let tracked = ["listed.swift": "a", "dist/app.js": "b", "past-cap.swift": "c",
                       "not-utf8.txt": "d", "dangling": "e", "removed.swift": "f"]
        for path in ["listed.swift", "dist/app.js", "past-cap.swift"] {
            try "present".write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        }
        try Data([0xff]).write(to: root.appendingPathComponent("not-utf8.txt"))
        try fm.createSymbolicLink(atPath: root.appendingPathComponent("dangling").path,
                                  withDestinationPath: "missing-target")

        let lookup = try TrackedFileLookup(in: root)
        var deletions: [String: String] = [:]
        try lookup.forEachMissing(in: tracked, excluding: ["listed.swift"]) { deletions[$0] = $1 }
        precondition(deletions == ["removed.swift": "f"], "An omitted but existing name was offered for deletion")

        try Data().write(to: root.appendingPathComponent("removed.swift"))
        let stillMissing = try lookup.isMissing("removed.swift")
        precondition(!stillMissing, "A recreated file must not pass the send-time deletion check")

        // A path below a regular file is an invalid lookup, not a confirmed deletion.
        do {
            try lookup.forEachMissing(in: ["listed.swift/child": "base"], excluding: []) { _, _ in
                fatalError("Lookup failure classified as a deletion")
            }
            fatalError("Lookup failure was swallowed")
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOTDIR) { }

        do {
            _ = try TrackedFileLookup(in: root.appendingPathComponent("unavailable-mirror"))
            fatalError("An unavailable mirror must not be treated as an empty directory")
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) { }

        print("Passed tracked-file deletion checks")
    }
}
