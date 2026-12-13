import AppKit
import Foundation
import Observation
import SwiftUI

struct TodoTag: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var hexColor: String

    init(id: UUID = UUID(), name: String, hexColor: String) {
        self.id = id
        self.name = name
        self.hexColor = hexColor
    }
}

struct TodoItem: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var title: String
    var isCompleted: Bool
    var tagID: UUID?

    init(id: UUID = UUID(), title: String, isCompleted: Bool = false, tagID: UUID? = nil) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.tagID = tagID
    }
}

private struct PersistedStoreData: Codable {
    var dateKeys: [String]?
    var selectedDateKey: String
    var tasksByDate: [String: [TodoItem]]
    var tags: [TodoTag]
    var windowWidth: Double?
    var windowHeight: Double?
}

@Observable
@MainActor
final class TodoStore {
    static let shared = TodoStore()

    var dateKeys: [String] = []
    var selectedDateKey: String = ""
    var tasksByDate: [String: [TodoItem]] = [:]
    var tags: [TodoTag] = []
    var windowWidth: Double = 340
    var windowHeight: Double = 462
    @ObservationIgnored var taskRowBottomOffsets: [CGFloat] = []

    /// Total days generated in the continuous upcoming strip starting from Today (1 full year).
    private let upcomingDayCount = 365

    static let distinctTagPalette: [String] = [
        "#FFE066", // Brutalist Yellow
        "#A0E7E5", // Mint Cyan
        "#FFAEBC", // Pastel Coral
        "#B4F8C8", // Acid Mint
        "#CDB4DB", // Soft Lavender
        "#FF9F1C", // Signal Orange
        "#BDE0FE", // Sky Blue
        "#FDE2E4", // Blush Pink
        "#D8F3DC", // Sage Green
        "#FFC8DD", // Bubblegum
        "#E2ECE9", // Cool Mist
        "#F9C74F"  // Amber Gold
    ]

    private static let keyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let tabFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MM/dd"
        return formatter
    }()

    private let storageURL: URL
    private var lastProcessedDayKey: String = ""
    private var dayChangeObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var midnightTimer: Timer?

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = appSupport.appendingPathComponent("DeskTodo", isDirectory: true)
        self.storageURL = directory.appendingPathComponent("desktodo_data.json")
        load()
        setupRolloverMonitors()
    }

    var todayKey: String {
        dateKey(for: Date())
    }

    var currentTasks: [TodoItem] {
        get { tasksByDate[selectedDateKey] ?? [] }
        set {
            tasksByDate[selectedDateKey] = newValue
            save()
        }
    }

    var firstIncompleteTodayTask: TodoItem? {
        (tasksByDate[todayKey] ?? []).first(where: { !$0.isCompleted })
    }

    func dateKey(for date: Date) -> String {
        Self.keyFormatter.string(from: Calendar.current.startOfDay(for: date))
    }

    func date(from key: String) -> Date? {
        Self.keyFormatter.date(from: key)
    }

    func formattedTabTitle(for key: String) -> String {
        guard let date = date(from: key) else { return key.uppercased() }
        return Self.tabFormatter.string(from: date).uppercased()
    }

    func selectDateKey(_ key: String) {
        guard dateKeys.contains(key) else { return }
        selectedDateKey = key
        save()
    }

    func addTask(title: String, tagID: UUID?) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = tasksByDate[selectedDateKey] ?? []
        list.append(TodoItem(title: trimmed, isCompleted: false, tagID: tagID))
        tasksByDate[selectedDateKey] = list
        save()
    }

    @discardableResult
    func toggleTask(_ id: UUID) -> Bool {
        guard var list = tasksByDate[selectedDateKey],
              let index = list.firstIndex(where: { $0.id == id }) else { return false }
        list[index].isCompleted.toggle()
        let becameCompleted = list[index].isCompleted
        tasksByDate[selectedDateKey] = list
        save()
        return becameCompleted
    }

    func updateTaskTitle(_ id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var list = tasksByDate[selectedDateKey],
              let index = list.firstIndex(where: { $0.id == id }) else { return }
        guard list[index].title != trimmed else { return }
        list[index].title = trimmed
        tasksByDate[selectedDateKey] = list
        save()
    }

    func deleteTask(_ id: UUID) {
        guard var list = tasksByDate[selectedDateKey] else { return }
        list.removeAll { $0.id == id }
        tasksByDate[selectedDateKey] = list
        save()
    }

    func moveTasks(from source: IndexSet, to destination: Int) {
        var list = tasksByDate[selectedDateKey] ?? []
        list.move(fromOffsets: source, toOffset: destination)
        tasksByDate[selectedDateKey] = list
        save()
    }

    func tag(for id: UUID?) -> TodoTag? {
        guard let id else { return nil }
        return tags.first(where: { $0.id == id })
    }

    @discardableResult
    func createTagWithAutoColor(name: String) -> TodoTag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let hex = nextDistinctTagHex()
        let tag = TodoTag(name: trimmed.uppercased(), hexColor: hex.uppercased())
        tags.append(tag)
        save()
        return tag
    }

    func deleteTag(_ id: UUID) {
        tags.removeAll { $0.id == id }
        for key in tasksByDate.keys {
            guard var items = tasksByDate[key] else { continue }
            var changed = false
            for idx in items.indices where items[idx].tagID == id {
                items[idx].tagID = nil
                changed = true
            }
            if changed {
                tasksByDate[key] = items
            }
        }
        save()
    }

    func nextDistinctTagHex() -> String {
        let usedHexes = Set(tags.map { $0.hexColor.uppercased() })
        if let available = Self.distinctTagPalette.first(where: { !usedHexes.contains($0.uppercased()) }) {
            return available
        }

        // Generate a distinct pastel/brutalist color if all curated palette colors are in use.
        var step = tags.count
        for _ in 0..<64 {
            let hue = Double((step * 137) % 360) / 360.0
            let nsColor = NSColor(calibratedHue: hue, saturation: 0.45, brightness: 0.94, alpha: 1.0)
            let candidate = nsColor.toHexString().uppercased()
            if !usedHexes.contains(candidate) {
                return candidate
            }
            step += 1
        }
        return "#FFE066"
    }

    func updateWindowSize(width: Double, height: Double) {
        let clampedW = max(280, width)
        let clampedH = max(300, height)
        if abs(windowWidth - clampedW) > 0.5 || abs(windowHeight - clampedH) > 0.5 {
            windowWidth = clampedW
            windowHeight = clampedH
            save()
        }
    }

    // MARK: - Continuous Date Strip & Rollover

    func performDayRolloverIfNeeded() {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: Date())
        let currentTodayKey = dateKey(for: todayStart)

        let generatedKeys = generateUpcomingDateKeys(from: todayStart, count: upcomingDayCount)
        let pastKeys = tasksByDate.keys.filter { $0 < currentTodayKey }.sorted()

        let dayChanged = (lastProcessedDayKey != currentTodayKey)
        let hasPastKeysToPurge = !pastKeys.isEmpty
        let needsStripRefresh = (dateKeys.first != currentTodayKey || dateKeys.count != upcomingDayCount)

        guard dayChanged || hasPastKeysToPurge || needsStripRefresh else { return }

        // 1. Roll over any unchecked tasks from past days into Today without duplicating.
        var todayItems = tasksByDate[currentTodayKey] ?? []
        for pastKey in pastKeys {
            guard let pastItems = tasksByDate[pastKey] else { continue }
            for item in pastItems where !item.isCompleted {
                let alreadyExists = todayItems.contains { existing in
                    existing.id == item.id ||
                    (existing.title == item.title && existing.tagID == item.tagID)
                }
                if !alreadyExists {
                    todayItems.append(
                        TodoItem(
                            id: item.id,
                            title: item.title,
                            isCompleted: false,
                            tagID: item.tagID
                        )
                    )
                }
            }
        }
        if !todayItems.isEmpty || tasksByDate[currentTodayKey] != nil {
            tasksByDate[currentTodayKey] = todayItems
        }

        // 2. Purge all past days older than today from storage.
        for pastKey in pastKeys {
            tasksByDate.removeValue(forKey: pastKey)
        }

        // 3. Update continuous date strip starting at Today.
        dateKeys = generatedKeys
        if selectedDateKey.isEmpty || selectedDateKey < currentTodayKey || !dateKeys.contains(selectedDateKey) {
            selectedDateKey = currentTodayKey
        }

        lastProcessedDayKey = currentTodayKey
        save()
        scheduleMidnightTimer()
    }

    private func generateUpcomingDateKeys(from startDate: Date, count: Int) -> [String] {
        let calendar = Calendar.current
        var keys: [String] = []
        keys.reserveCapacity(count)
        for offset in 0..<count {
            if let day = calendar.date(byAdding: .day, value: offset, to: startDate) {
                keys.append(dateKey(for: day))
            }
        }
        return keys
    }

    private func setupRolloverMonitors() {
        dayChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.performDayRolloverIfNeeded()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.performDayRolloverIfNeeded()
            }
        }

        scheduleMidnightTimer()
    }

    private func scheduleMidnightTimer() {
        midnightTimer?.invalidate()
        let calendar = Calendar.current
        let now = Date()
        guard let nextMidnight = calendar.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 1),
            matchingPolicy: .nextTime
        ) else { return }

        let interval = max(1, nextMidnight.timeIntervalSince(now))
        midnightTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.performDayRolloverIfNeeded()
            }
        }
    }

    // MARK: - Persistence

    private func load() {
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode(PersistedStoreData.self, from: data) {
            self.tasksByDate = decoded.tasksByDate
            self.tags = decoded.tags
            self.windowWidth = decoded.windowWidth ?? 340
            self.windowHeight = decoded.windowHeight ?? 460
            self.selectedDateKey = decoded.selectedDateKey
            performDayRolloverIfNeeded()
            return
        }

        self.tasksByDate = [:]
        self.tags = []
        self.selectedDateKey = todayKey
        performDayRolloverIfNeeded()
    }

    func save() {
        // Persist only non-empty task buckets (or today) so JSON remains compact and lightweight.
        let nonEmptyTasks = tasksByDate.filter { key, items in
            key >= todayKey && !items.isEmpty
        }

        let payload = PersistedStoreData(
            dateKeys: nil,
            selectedDateKey: selectedDateKey,
            tasksByDate: nonEmptyTasks,
            tags: tags,
            windowWidth: windowWidth,
            windowHeight: windowHeight
        )
        do {
            let folder = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(payload)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            NSLog("DeskTodo failed to persist data: \(error.localizedDescription)")
        }
    }
}
