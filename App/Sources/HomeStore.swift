import Foundation
import ScanKit

/// Keeps each home in its own folder, laid out exactly as it is sent: scan.json, photos, depth and RoomPlan's own records.
@MainActor
final class HomeStore: ObservableObject {
    @Published private(set) var homes: [HomeScan] = []
    @Published var problem: String?

    private let root: URL

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let sample = arguments.contains("-sample")
        root = sample ? FileManager.default.temporaryDirectory.appendingPathComponent("sample-homes") : URL.documentsDirectory.appendingPathComponent("Homes")
        if sample { loadSample() }
        load()
    }

    func folder(of home: UUID) -> URL { root.appendingPathComponent(home.uuidString) }

    func home(_ id: UUID) -> HomeScan? { homes.first { $0.id == id } }

    func save(_ home: HomeScan) {
        do {
            let folder = folder(of: home.id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try HomeScan.encoder.encode(home).write(to: folder.appendingPathComponent("scan.json"), options: [.atomic, .completeFileProtection])
            homes.removeAll { $0.id == home.id }
            homes.append(home)
            homes.sort { $0.createdAt > $1.createdAt }
        } catch {
            problem = "This home could not be saved. Check that your phone has free space, then try again."
        }
    }

    func change(_ id: UUID, _ edit: (inout HomeScan) -> Void) {
        guard var home = home(id) else { return }
        edit(&home)
        save(home)
        prune(home)
    }

    func delete(_ home: HomeScan) {
        try? FileManager.default.removeItem(at: folder(of: home.id))
        homes.removeAll { $0.id == home.id }
    }

    /// One file that holds the whole scan, ready to share.
    func archive(_ home: HomeScan) async throws -> URL {
        let folder = folder(of: home.id)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -"))
        let name = String(home.name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        return try await Task.detached {
            let target = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).homescan.zip")
            var refused: NSError?
            var result = Result<Void, Error>.failure(CocoaError(.fileWriteUnknown))
            // Reading a folder "for uploading" makes the system hand over a zip of it.
            NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &refused) { zip in
                result = Result {
                    try? FileManager.default.removeItem(at: target)
                    try FileManager.default.copyItem(at: zip, to: target)
                }
            }
            if let refused { throw refused }
            try result.get()
            return target
        }.value
    }

    /// Deletes files left behind by rooms that were scanned again or taken out.
    private func prune(_ home: HomeScan) {
        let folder = folder(of: home.id)
        var used = Set(home.photos.map(\.file))
        used.formUnion(home.photos.compactMap(\.depth))
        used.formUnion(home.rooms.compactMap { $0.shape?.source })
        for part in ["photos", "roomplan"] {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(part).path)) ?? [] where !used.contains("\(part)/\(file)") {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(part).appendingPathComponent(file))
            }
        }
    }

    private func load() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        homes = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("scan.json")) else { return nil }
            return try? HomeScan.decoder.decode(HomeScan.self, from: data)
        }.sorted { $0.createdAt > $1.createdAt }
    }

    private func loadSample() {
        try? FileManager.default.removeItem(at: root)
        guard let file = Bundle.main.url(forResource: "scan", withExtension: "json", subdirectory: "garden-flat"),
              var home = try? HomeScan.decoder.decode(HomeScan.self, from: Data(contentsOf: file)) else { return }
        if ProcessInfo.processInfo.arguments.contains("-open-doors") { home.doorsToNowhere.forEach { home.leave($0.id, closed: false) } }
        save(home)
    }
}
