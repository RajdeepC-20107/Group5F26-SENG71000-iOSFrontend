import Foundation

struct PendingDriveUpload: Codable, Identifiable {
    let id: UUID
    let userID: Int
    let fileName: String
    let createdAt: Date
}

final class PendingDriveUploadStore {
    private let directoryURL: URL
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let supportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        directoryURL = supportDirectory.appendingPathComponent("PendingDriveUploads", isDirectory: true)
    }

    func enqueue(fileAt sourceURL: URL, userID: Int) throws -> PendingDriveUpload {
        try ensureDirectoryExists()

        let id = UUID()
        let filename = "\(id.uuidString).gpx"
        let destination = directoryURL.appendingPathComponent(filename)
        try fileManager.copyItem(at: sourceURL, to: destination)

        let upload = PendingDriveUpload(
            id: id,
            userID: userID,
            fileName: filename,
            createdAt: Date()
        )

        do {
            let metadata = try JSONEncoder().encode(upload)
            try metadata.write(to: metadataURL(for: upload), options: .atomic)
            return upload
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }
    }

    func allPending() throws -> [PendingDriveUpload] {
        try ensureDirectoryExists()
        let files = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )

        return files
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { try? Data(contentsOf: $0) }
            .compactMap { try? JSONDecoder().decode(PendingDriveUpload.self, from: $0) }
            .filter { fileManager.fileExists(atPath: fileURL(for: $0).path) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func fileURL(for upload: PendingDriveUpload) -> URL {
        directoryURL.appendingPathComponent(upload.fileName)
    }

    func remove(_ upload: PendingDriveUpload) {
        try? fileManager.removeItem(at: fileURL(for: upload))
        try? fileManager.removeItem(at: metadataURL(for: upload))
    }

    private func metadataURL(for upload: PendingDriveUpload) -> URL {
        directoryURL.appendingPathComponent("\(upload.id.uuidString).json")
    }

    private func ensureDirectoryExists() throws {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }
}
