import Foundation
import Combine

/// Persists recorded TrackSessions locally as JSON files in `Documents/Tracks/`.
final class TrackStore: ObservableObject {
    @Published var sessions: [TrackSession] = []

    private let directoryURL: URL
    private let draftURL: URL
    private let ioQueue = DispatchQueue(label: "com.mototrack.trackstore.io", qos: .utility)

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        directoryURL = docs.appendingPathComponent("Tracks", isDirectory: true)
        draftURL = directoryURL.appendingPathComponent("active_draft.json")
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        loadAll()
    }

    func saveDraft(session: TrackSession) {
        let url = draftURL
        ioQueue.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(session) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    func loadDraft() -> TrackSession? {
        guard let data = try? Data(contentsOf: draftURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TrackSession.self, from: data)
    }

    func clearDraft() {
        let url = draftURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func recoverDraftIfNeeded() {
        guard var draft = loadDraft(), !draft.points.isEmpty else {
            clearDraft()
            return
        }
        if draft.endTime == nil {
            draft.endTime = draft.points.last?.timestamp ?? Date()
        }
        if !draft.name.hasSuffix("（已恢复）") {
            draft.name += "（已恢复）"
        }
        save(session: draft)
        clearDraft()
    }

    func cleanTemporaryExports() {
        ioQueue.async {
            let tmp = FileManager.default.temporaryDirectory
            guard let items = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) else { return }
            for url in items {
                let ext = url.pathExtension.lowercased()
                if ext == "gpx" || url.lastPathComponent.hasPrefix("MotoTrack_Poster_") {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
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
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != "active_draft.json" }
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
