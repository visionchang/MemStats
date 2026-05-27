import WidgetKit
import SwiftUI

struct MemStatsWidgetEntry: TimelineEntry {
    let date: Date
    let entries: [SharedMemoryEntry]
}

struct MemStatsWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> MemStatsWidgetEntry {
        MemStatsWidgetEntry(date: Date(), entries: sampleEntries)
    }

    func getSnapshot(in context: Context, completion: @escaping (MemStatsWidgetEntry) -> Void) {
        completion(makeEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MemStatsWidgetEntry>) -> Void) {
        let entry = makeEntry()
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }

    private func makeEntry() -> MemStatsWidgetEntry {
        if let snapshot = MemorySnapshotStore.load() {
            return MemStatsWidgetEntry(date: snapshot.updatedAt, entries: snapshot.entries)
        }

        return MemStatsWidgetEntry(date: Date(), entries: [])
    }

    private var sampleEntries: [SharedMemoryEntry] {
        [
            SharedMemoryEntry(id: 1, name: "Safari", usageBytes: 512 * 1024 * 1024, iconData: nil),
            SharedMemoryEntry(id: 2, name: "Cursor", usageBytes: 384 * 1024 * 1024, iconData: nil),
            SharedMemoryEntry(id: 3, name: "Xcode", usageBytes: 256 * 1024 * 1024, iconData: nil)
        ]
    }
}

struct MemStatsWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MemStatsWidgetEntry

    private var visibleEntries: [SharedMemoryEntry] {
        switch family {
        case .systemSmall:
            return Array(entry.entries.prefix(3))
        case .systemMedium:
            return Array(entry.entries.prefix(5))
        case .systemLarge:
            return Array(entry.entries.prefix(12))
        default:
            return Array(entry.entries.prefix(12))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Memory Usage")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(entry.date, style: .time)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            if visibleEntries.isEmpty {
                Spacer()
                Text("Open MemStats to refresh data")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(visibleEntries) { item in
                    HStack(spacing: 8) {
                        Text(item.name)
                            .lineLimit(1)
                            .font(.system(size: 14))
                        Spacer()
                        Text(item.formattedUsage)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 12)
    }
}

struct MemStatsWidget: Widget {
    let kind = "MemStatsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MemStatsWidgetProvider()) { entry in
            MemStatsWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Memory Usage")
        .description("Shows the apps using the most memory.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct MemStatsWidgetBundle: WidgetBundle {
    var body: some Widget {
        MemStatsWidget()
    }
}
