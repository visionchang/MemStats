import Foundation

struct SharedMemoryEntry: Codable, Identifiable {
    let id: Int32
    let name: String
    let usageBytes: UInt64
    let iconData: Data?

    var formattedUsage: String {
        ByteCountFormatter.string(fromByteCount: Int64(usageBytes), countStyle: .memory)
    }
}

struct MemorySnapshot: Codable {
    let updatedAt: Date
    let entries: [SharedMemoryEntry]
}

enum MemorySnapshotStore {
    static let appGroupID = "group.com.jiahang.MemStats"
    private static let snapshotKey = "memorySnapshot"

    static func save(_ snapshot: MemorySnapshot) {
        guard let defaults = UserDefaults(suiteName: appGroupID) else {
            return
        }

        guard let data = try? JSONEncoder().encode(snapshot) else {
            return
        }

        defaults.set(data, forKey: snapshotKey)
    }

    static func load() -> MemorySnapshot? {
        guard
            let defaults = UserDefaults(suiteName: appGroupID),
            let data = defaults.data(forKey: snapshotKey),
            let snapshot = try? JSONDecoder().decode(MemorySnapshot.self, from: data)
        else {
            return nil
        }

        return snapshot
    }
}
