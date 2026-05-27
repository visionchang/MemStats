import SwiftUI
import AppKit
import Combine
import Darwin
import WidgetKit

struct ContentView: View {
    @StateObject private var viewModel = MemoryStatsViewModel()

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("App Memory Usage")
                    .font(.title2)
                    .bold()
                Spacer()
                if let updatedAt = viewModel.lastUpdatedAt {
                    Text("Updated \(updatedAt.formatted(date: .omitted, time: .standard))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Refresh") {
                    viewModel.refresh()
                }
            }

            List(viewModel.appMemoryList) { item in
                HStack(spacing: 12) {
                    Image(nsImage: item.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 24, height: 24)
                    Text(item.name)
                        .lineLimit(1)
                    Spacer()
                    Text(item.formattedUsage)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .listRowSeparatorTint(Color(nsColor: .separatorColor).opacity(0.22))
            }
            .listStyle(.plain)
            .frame(maxHeight: .infinity)
        }
        .padding(16)
        .frame(minWidth: 310, minHeight: 520)
        .background(Color.white)
        .background(WindowFullscreenDisabler())
        .onAppear {
            viewModel.refresh()
        }
    }
}

private struct WindowFullscreenDisabler: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        configure(windowFor: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        configure(windowFor: nsView)
    }

    private func configure(windowFor view: NSView) {
        DispatchQueue.main.async {
            guard let window = view.window else {
                return
            }
            window.collectionBehavior.insert(.fullScreenNone)
            window.standardWindowButton(.zoomButton)?.isEnabled = false
        }
    }
}

struct AppMemoryEntry: Identifiable {
    let id: pid_t
    let pid: pid_t
    let name: String
    let icon: NSImage
    let usageBytes: UInt64

    var formattedUsage: String {
        ByteCountFormatter.string(fromByteCount: Int64(usageBytes), countStyle: .memory)
    }
}

final class MemoryStatsViewModel: ObservableObject {
    private typealias ProcPidRusageFunction = @convention(c) (Int32, Int32, UnsafeMutableRawPointer?) -> Int32

    @Published var appMemoryList: [AppMemoryEntry] = []
    @Published var lastUpdatedAt: Date?

    private var timer: Timer?
    private var isRefreshing = false
    private static let procPidRusage: ProcPidRusageFunction? = {
        guard
            let handle = dlopen(nil, RTLD_NOW),
            let symbol = dlsym(handle, "proc_pid_rusage")
        else {
            return nil
        }

        return unsafeBitCast(symbol, to: ProcPidRusageFunction.self)
    }()

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        timer?.invalidate()
    }

    func refresh() {
        if isRefreshing {
            return
        }
        isRefreshing = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let appSnapshots = Self.collectAppSnapshots()
            let processTree = Self.collectProcessTree()
            var footprintCache: [pid_t: UInt64] = [:]
            let entries = Self.buildEntries(
                appSnapshots: appSnapshots,
                processTree: processTree,
                footprintCache: &footprintCache
            )
            let sortedEntries = entries.sorted { $0.usageBytes > $1.usageBytes }
            let updatedAt = Date()

            DispatchQueue.main.async {
                self?.appMemoryList = sortedEntries
                self?.lastUpdatedAt = updatedAt
                self?.isRefreshing = false
            }

            Self.persistSnapshot(sortedEntries, updatedAt: updatedAt)
        }
    }

    private static func collectAppSnapshots() -> [AppSnapshot] {
        NSWorkspace.shared.runningApplications.compactMap { app -> AppSnapshot? in
            let appPID = app.processIdentifier
            if appPID <= 0 {
                return nil
            }

            let bundlePath = app.bundleURL?.path
            if let bundlePath,
               rootApplicationPath(for: bundlePath) != bundlePath {
                return nil
            }

            if app.activationPolicy == .prohibited {
                return nil
            }

            return AppSnapshot(
                pid: appPID,
                name: app.localizedName ?? app.bundleIdentifier ?? "PID \(appPID)",
                icon: app.icon ?? NSImage(named: NSImage.applicationIconName) ?? NSImage(),
                bundlePath: bundlePath
            )
        }
    }

    private static func persistSnapshot(_ entries: [AppMemoryEntry], updatedAt: Date) {
        let sharedEntries = entries.map { entry in
            SharedMemoryEntry(
                id: entry.pid,
                name: entry.name,
                usageBytes: entry.usageBytes,
                iconData: nil
            )
        }

        MemorySnapshotStore.save(
            MemorySnapshot(updatedAt: updatedAt, entries: sharedEntries)
        )
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func buildEntries(
        appSnapshots: [AppSnapshot],
        processTree: [pid_t: ProcessTreeInfo],
        footprintCache: inout [pid_t: UInt64]
    ) -> [AppMemoryEntry] {
        let childrenByParent = Dictionary(grouping: processTree.values, by: { $0.parentPID })
            .mapValues { $0.map(\.pid) }
        let groupedApps = groupRelatedApps(appSnapshots)

        return groupedApps.map { group in
            let primary = group[0]
            let usageBytes = totalMemoryBytes(
                for: group,
                processTree: processTree,
                childrenByParent: childrenByParent,
                footprintCache: &footprintCache
            )

            return AppMemoryEntry(
                id: primary.pid,
                pid: primary.pid,
                name: primary.name,
                icon: primary.icon,
                usageBytes: usageBytes
            )
        }
    }

    private static func groupRelatedApps(_ appSnapshots: [AppSnapshot]) -> [[AppSnapshot]] {
        let count = appSnapshots.count
        guard count > 0 else {
            return []
        }

        var parent = Array(0..<count)

        func find(_ index: Int) -> Int {
            var current = index
            while parent[current] != current {
                parent[current] = parent[parent[current]]
                current = parent[current]
            }
            return current
        }

        func unite(_ lhs: Int, _ rhs: Int) {
            let rootL = find(lhs)
            let rootR = find(rhs)
            if rootL != rootR {
                parent[rootR] = rootL
            }
        }

        for lhs in 0..<count {
            for rhs in (lhs + 1)..<count {
                if shouldGroup(appSnapshots[lhs], appSnapshots[rhs]) {
                    unite(lhs, rhs)
                }
            }
        }

        var groupedIndices: [Int: [Int]] = [:]
        for index in 0..<count {
            groupedIndices[find(index), default: []].append(index)
        }

        return groupedIndices.values.map { indices in
            indices
                .sorted { appSnapshots[$0].name.count < appSnapshots[$1].name.count }
                .map { appSnapshots[$0] }
        }
    }

    private static func shouldGroup(_ lhs: AppSnapshot, _ rhs: AppSnapshot) -> Bool {
        if
            let lhsPath = lhs.bundlePath,
            let rhsPath = rhs.bundlePath,
            lhsPath == rhsPath
        {
            return true
        }

        return isNameSatellite(primaryName: lhs.name, satelliteName: rhs.name)
            || isNameSatellite(primaryName: rhs.name, satelliteName: lhs.name)
    }

    private static func isNameSatellite(primaryName: String, satelliteName: String) -> Bool {
        if satelliteName.hasPrefix(primaryName + " ") {
            return true
        }

        if let quotedName = quotedLeadingName(in: satelliteName) {
            return quotedName == primaryName
        }

        return false
    }

    private static func quotedLeadingName(in name: String) -> String? {
        guard let first = name.first else {
            return nil
        }

        let quotePairs: [(Character, Character)] = [
            ("\"", "\""),
            ("\u{201C}", "\u{201D}"),
            ("「", "」"),
            ("『", "』"),
        ]

        for (openQuote, closeQuote) in quotePairs where first == openQuote {
            let rest = name.dropFirst()
            guard let closeIndex = rest.firstIndex(of: closeQuote) else {
                continue
            }
            return String(rest[..<closeIndex])
        }

        return nil
    }

    private static func totalMemoryBytes(
        for apps: [AppSnapshot],
        processTree: [pid_t: ProcessTreeInfo],
        childrenByParent: [pid_t: [pid_t]],
        footprintCache: inout [pid_t: UInt64]
    ) -> UInt64 {
        var ownedPIDs = Set<pid_t>()
        for app in apps {
            ownedPIDs.insert(app.pid)

            if let bundlePath = app.bundlePath {
                for process in processTree.values {
                    if process.commandPath.hasPrefix(bundlePath + "/") {
                        ownedPIDs.insert(process.pid)
                    }
                }
            }
        }

        var visited = Set<pid_t>()
        var totalBytes: UInt64 = 0
        var stack = Array(ownedPIDs)

        while let currentPID = stack.popLast() {
            if visited.contains(currentPID) {
                continue
            }
            visited.insert(currentPID)

            if processTree[currentPID] != nil {
                if footprintCache[currentPID] == nil {
                    footprintCache[currentPID] = physicalFootprintBytes(pid: currentPID) ?? 0
                }
                totalBytes += footprintCache[currentPID] ?? 0
            }

            if let children = childrenByParent[currentPID] {
                stack.append(contentsOf: children)
            }
        }

        return totalBytes
    }

    private static func collectProcessTree() -> [pid_t: ProcessTreeInfo] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,ppid=,comm="]

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()

        do {
            try process.run()
        } catch {
            return [:]
        }

        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            return [:]
        }

        guard let content = String(data: data, encoding: .utf8) else {
            return [:]
        }

        var results: [pid_t: ProcessTreeInfo] = [:]
        let lines = content.split(separator: "\n")
        for line in lines {
            let columns = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            if columns.count < 3 {
                continue
            }

            guard
                let pidValue = Int32(columns[0]),
                let ppidValue = Int32(columns[1])
            else {
                continue
            }

            results[pidValue] = ProcessTreeInfo(
                pid: pidValue,
                parentPID: ppidValue,
                commandPath: String(columns[2])
            )
        }

        return results
    }

    private static func physicalFootprintBytes(pid: pid_t) -> UInt64? {
        guard let procPidRusage else {
            return nil
        }

        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            procPidRusage(pid, RUSAGE_INFO_V4, UnsafeMutableRawPointer($0))
        }

        if result != 0 {
            return nil
        }

        return usage.ri_phys_footprint
    }

    private static func rootApplicationPath(for path: String) -> String? {
        let components = URL(fileURLWithPath: path).pathComponents
        guard let appIndex = components.firstIndex(where: { $0.hasSuffix(".app") }) else {
            return nil
        }

        return NSString.path(withComponents: Array(components.prefix(appIndex + 1)))
    }
}

struct AppSnapshot {
    let pid: pid_t
    let name: String
    let icon: NSImage
    let bundlePath: String?
}

struct ProcessTreeInfo {
    let pid: pid_t
    let parentPID: pid_t
    let commandPath: String
}

#Preview {
    ContentView()
}
