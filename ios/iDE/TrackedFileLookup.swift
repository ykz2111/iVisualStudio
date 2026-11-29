import Darwin
import Foundation

/// Probe tracked names relative to the actual mirror, not the capped list used for discovery.
struct TrackedFileLookup {
    private let directory: FileHandle

    init(in root: URL) throws {
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSURLErrorKey: root])
        }
        directory = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func isMissing(_ path: String) throws -> Bool {
        var info = stat()
        // A dangling symlink still occupies the name. Permission and I/O errors aren't deletions.
        if fstatat(directory.fileDescriptor, path, &info, AT_SYMLINK_NOFOLLOW) == 0 { return false }
        let code = errno
        if code == ENOENT { return true }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: path])
    }

    func forEachMissing(in tracked: [String: String], excluding listedPaths: [String],
                        _ onMissing: (String, String) -> Void) throws {
        let listed = Set(listedPaths)
        for (path, baseline) in tracked where !listed.contains(path) {
            if try isMissing(path) { onMissing(path, baseline) }
        }
    }
}
