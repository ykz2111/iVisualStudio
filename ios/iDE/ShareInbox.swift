import Foundation

/// One UTF-8 file per Share sheet action. Files stay in the app group until
/// the user chooses a workspace in iVisualStudio.
enum ShareInbox {
    static let groupID = "group.com.groovelabs.ide.shared"
    static let maximumBytes = 400_000
    private static let maximumItems = 12

    struct Item: Codable, Identifiable {
        let id: UUID
        let fileName: String
        fileprivate let contents: Data
    }

    enum Failure: LocalizedError {
        case unavailable
        case notFile
        case invalidName
        case tooLarge
        case notText
        case inboxFull
        case destinationExists

        var errorDescription: String? {
            switch self {
            case .unavailable: return "The shared inbox is unavailable on this installation."
            case .notFile: return "Choose one regular file to share."
            case .invalidName: return "The file name cannot be used in a workspace."
            case .tooLarge: return "The file is larger than 400 KB."
            case .notText: return "The file must contain UTF-8 text."
            case .inboxFull: return "Import or discard an inbox item in iVisualStudio before sharing another file."
            case .destinationExists: return "A file with this name already exists in the chosen workspace."
            }
        }
    }

    static func enqueue(fileURL: URL, suggestedName: String?) throws {
        guard fileURL.isFileURL else { throw Failure.notFile }
        let access = fileURL.startAccessingSecurityScopedResource()
        defer { if access { fileURL.stopAccessingSecurityScopedResource() } }
        let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw Failure.notFile }
        let name = suggestedName.flatMap { $0.isEmpty ? nil : $0 } ?? fileURL.lastPathComponent
        let fileName = URL(fileURLWithPath: name).pathExtension.isEmpty && !fileURL.pathExtension.isEmpty
            ? name + "." + fileURL.pathExtension
            : name
        try validateName(fileName)
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var data = Data()
        while data.count <= maximumBytes,
              let chunk = try handle.read(upToCount: min(65_536, maximumBytes + 1 - data.count)),
              !chunk.isEmpty {
            data.append(chunk)
        }
        try validateContents(data)

        let directory = try inboxDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard try itemURLs(in: directory).count < maximumItems else { throw Failure.inboxFull }
        let item = Item(id: UUID(), fileName: fileName, contents: data)
        let file = itemURL(item.id, in: directory)
        try JSONEncoder().encode(item).write(to: file, options: .atomic)
    }

    static func items() throws -> [Item] {
        let directory = try inboxDirectory()
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try itemURLs(in: directory).map { file in
            let item = try JSONDecoder().decode(Item.self, from: Data(contentsOf: file))
            guard itemURL(item.id, in: directory) == file else { throw Failure.notFile }
            return item
        }
    }

    static func write(_ item: Item, into directory: URL) throws -> URL {
        try validateName(item.fileName)
        try validateContents(item.contents)
        let target = directory.appendingPathComponent(item.fileName, isDirectory: false)
        let scratch = directory.appendingPathComponent(".ide-share-\(UUID().uuidString).tmp", isDirectory: false)
        guard !FileManager.default.fileExists(atPath: target.path) else { throw Failure.destinationExists }
        defer { try? FileManager.default.removeItem(at: scratch) }
        try item.contents.write(to: scratch, options: .withoutOverwriting)
        // moveItem also refuses an existing destination, including a symlink.
        do {
            try FileManager.default.moveItem(at: scratch, to: target)
        } catch CocoaError.fileWriteFileExists {
            throw Failure.destinationExists
        }
        return target
    }

    static func remove(_ item: Item) throws {
        let directory = try inboxDirectory()
        try FileManager.default.removeItem(at: itemURL(item.id, in: directory))
    }

    private static func inboxDirectory() throws -> URL {
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) else {
            throw Failure.unavailable
        }
        return group.appendingPathComponent("Shared Files", isDirectory: true)
    }

    private static func itemURLs(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func itemURL(_ id: UUID, in directory: URL) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json", isDirectory: false)
    }

    private static func validateName(_ fileName: String) throws {
        guard !fileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              fileName.utf8.count <= 240, fileName != ".", fileName != "..", fileName.lowercased() != ".git",
              fileName.rangeOfCharacter(from: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))) == nil else {
            throw Failure.invalidName
        }
    }

    private static func validateContents(_ data: Data) throws {
        guard data.count <= maximumBytes else { throw Failure.tooLarge }
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil else { throw Failure.notText }
    }
}
