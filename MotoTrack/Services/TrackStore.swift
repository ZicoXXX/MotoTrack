import Foundation
import Combine

/// Persists recorded TrackSessions locally as JSON files in `Documents/Tracks/`.
final class TrackStore: ObservableObject {
    @Published var sessions: [TrackSession] = []

    private let directoryURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        directoryURL = docs.appendingPathComponent("Tracks", isDirectory: true)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        loadAll()
    }

    func loadAll() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else {
            return
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let loaded = files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> TrackSession? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(TrackSession.self, from: data)
            }
            .sorted { $0.startTime > $1.startTime }

        DispatchQueue.main.async {
            self.sessions = loaded
        }
    }

    func save(session: TrackSession) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(session) else { return }

        let url = directoryURL.appendingPathComponent("\(session.id.uuidString).json")
        try? data.write(to: url, options: .atomic)
        loadAll()
    }

    func delete(session: TrackSession) {
        let url = directoryURL.appendingPathComponent("\(session.id.uuidString).json")
        try? FileManager.default.removeItem(at: url)
        loadAll()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets {
            guard sessions.indices.contains(index) else { continue }
            let url = directoryURL.appendingPathComponent("\(sessions[index].id.uuidString).json")
            try? FileManager.default.removeItem(at: url)
        }
        loadAll()
    }
}
