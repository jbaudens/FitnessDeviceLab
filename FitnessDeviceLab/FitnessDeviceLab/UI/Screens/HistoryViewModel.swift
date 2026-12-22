import Foundation
import Observation

/// Represents a single day cell inside the History month calendar grid.
public nonisolated struct CalendarDayCellModel: Identifiable, Hashable, Sendable {
    public var id: String { dayKey }
    public let dayKey: String
    public let date: Date
    public let dayNumber: Int
    public let isInDisplayedMonth: Bool
    public let isToday: Bool
    public let isSelected: Bool
    public let completedCount: Int
    public let plannedCount: Int
    public let completedTSS: Double
    public let plannedTSS: Double
}

/// One 7-day row of the month calendar paired with weekly training rollups.
public nonisolated struct CalendarWeekSummary: Identifiable, Sendable {
    public let id: String
    public let days: [CalendarDayCellModel]
    public let completedCount: Int
    public let completedDurationSeconds: TimeInterval
    public let completedTSS: Double
    public let plannedCount: Int
    public let plannedTSS: Double
}

@Observable
@MainActor
public final class HistoryViewModel {
    public enum DisplayMode: String, CaseIterable, Identifiable, Sendable {
        case calendar = "Calendar"
        case list = "List"
        
        public var id: String { rawValue }
    }
    
    public let historyStore: SessionHistoryStore
    public let plannedStore: PlannedWorkoutStore
    public let settings: SettingsProvider
    
    private let intervalsClient: any IntervalsICUClientProtocol
    private let workoutRepository: WorkoutRepository?
    private let onLoadPlannedWorkout: ((StructuredWorkout) -> Void)?
    private let onOpenSettings: (() -> Void)?
    private let calendar: Calendar
    private let now: () -> Date
    
    public var displayMode: DisplayMode = .calendar
    public var displayedMonth: Date
    public var selectedDayKey: String
    
    public var selectedComparisonArchive: DualTrackpointArchive?
    public var sessionToDelete: RecordedSessionSummary?
    
    public var isSyncingIntervals: Bool = false
    public var intervalsSyncError: String? = nil
    public var actionFeedbackMessage: String? = nil
    
    public var loadingPlannedIDs: Set<Int> = []
    public var savedPlannedIDs: Set<Int> = []
    
    public var uploadingSessionIDs: Set<UUID> = []
    public var uploadedSessionIDs: Set<UUID> = []
    public var uploadErrors: [UUID: String] = [:]
    
    public var sessions: [RecordedSessionSummary] {
        historyStore.sessions
    }
    
    public var plannedWorkouts: [IntervalsPlannedWorkout] {
        plannedStore.plannedWorkouts
    }
    
    public var isIntervalsConfigured: Bool {
        settings.isIntervalsConfigured
    }
    
    public var lastSyncedAt: Date? {
        plannedStore.lastSyncedAt
    }
    
    public init(
        historyStore: SessionHistoryStore,
        settings: SettingsProvider,
        plannedStore: PlannedWorkoutStore? = nil,
        intervalsClient: (any IntervalsICUClientProtocol)? = nil,
        workoutRepository: WorkoutRepository? = nil,
        onLoadPlannedWorkout: ((StructuredWorkout) -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil,
        calendar: Calendar = .current,
        now: @escaping () -> Date = Date.init
    ) {
        self.historyStore = historyStore
        self.plannedStore = plannedStore ?? PlannedWorkoutStore.shared
        self.settings = settings
        self.intervalsClient = intervalsClient ?? IntervalsICUService.shared
        self.workoutRepository = workoutRepository
        self.onLoadPlannedWorkout = onLoadPlannedWorkout
        self.onOpenSettings = onOpenSettings
        self.calendar = calendar
        self.now = now
        
        let today = now()
        self.displayedMonth = Self.startOfMonth(for: today, calendar: calendar)
        self.selectedDayKey = Self.dayKey(for: today, calendar: calendar)
    }
    
    // MARK: - Calendar Date Math
    
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
    
    public static func startOfMonth(for date: Date, calendar: Calendar = .current) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? date
    }
    
    /// Localized weekday symbols ordered starting from `calendar.firstWeekday`.
    public var orderedWeekdaySymbols: [String] {
        let symbols = calendar.shortWeekdaySymbols
        guard !symbols.isEmpty else { return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"] }
        let startIndex = max(0, min(symbols.count - 1, calendar.firstWeekday - 1))
        return Array(symbols[startIndex...]) + Array(symbols[..<startIndex])
    }
    
    public var monthTitle: String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: displayedMonth)
    }
    
    public var selectedDateTitle: String {
        guard let date = date(fromDayKey: selectedDayKey) else { return selectedDayKey }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, MMM d"
        return formatter.string(from: date)
    }
    
    public var selectedDaySessions: [RecordedSessionSummary] {
        sessions(forDayKey: selectedDayKey)
    }
    
    public var selectedDayPlannedWorkouts: [IntervalsPlannedWorkout] {
        plannedWorkouts(forDayKey: selectedDayKey)
    }
    
    /// Planned workouts from today onward (shown at the top of List mode).
    public var upcomingPlannedWorkouts: [IntervalsPlannedWorkout] {
        let todayKey = Self.dayKey(for: now(), calendar: calendar)
        return plannedWorkouts.filter { $0.dayKey >= todayKey }
    }
    
    public func sessions(forDayKey key: String) -> [RecordedSessionSummary] {
        sessions.filter { Self.dayKey(for: $0.startTime, calendar: calendar) == key }
    }
    
    public func plannedWorkouts(forDayKey key: String) -> [IntervalsPlannedWorkout] {
        plannedWorkouts.filter { $0.dayKey == key }
    }
    
    public func selectDay(_ dayKey: String) {
        selectedDayKey = dayKey
        if let date = date(fromDayKey: dayKey) {
            let targetMonth = Self.startOfMonth(for: date, calendar: calendar)
            if targetMonth != displayedMonth {
                displayedMonth = targetMonth
            }
        }
    }
    
    public func previousMonth() {
        guard let prev = calendar.date(byAdding: .month, value: -1, to: displayedMonth) else { return }
        displayedMonth = Self.startOfMonth(for: prev, calendar: calendar)
    }
    
    public func nextMonth() {
        guard let next = calendar.date(byAdding: .month, value: 1, to: displayedMonth) else { return }
        displayedMonth = Self.startOfMonth(for: next, calendar: calendar)
    }
    
    public func jumpToToday() {
        let today = now()
        displayedMonth = Self.startOfMonth(for: today, calendar: calendar)
        selectedDayKey = Self.dayKey(for: today, calendar: calendar)
    }
    
    /// Completed and planned rollup totals for the currently displayed calendar month.
    public var monthRollup: (completedCount: Int, durationSeconds: TimeInterval, completedTSS: Double, plannedCount: Int) {
        let monthPrefix = String(Self.dayKey(for: displayedMonth, calendar: calendar).prefix(7))
        let monthSessions = sessions.filter { Self.dayKey(for: $0.startTime, calendar: calendar).hasPrefix(monthPrefix) }
        let monthPlanned = plannedWorkouts.filter { $0.dayKey.hasPrefix(monthPrefix) }
        let totalDuration = monthSessions.reduce(0.0) { $0 + $1.durationSeconds }
        let totalTSS = monthSessions.compactMap(\.tss).reduce(0.0, +)
        return (monthSessions.count, totalDuration, totalTSS, monthPlanned.count)
    }
    
    /// Builds 4–6 complete 7-day calendar weeks for `displayedMonth` along with per-week rollups.
    public var calendarWeeks: [CalendarWeekSummary] {
        guard let monthRange = calendar.range(of: .day, in: .month, for: displayedMonth),
              let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: displayedMonth)) else {
            return []
        }
        
        let firstWeekdayOfMonth = calendar.component(.weekday, from: firstOfMonth)
        let leadingPadding = (firstWeekdayOfMonth - calendar.firstWeekday + 7) % 7
        let totalDaysInMonth = monthRange.count
        let rawCellCount = leadingPadding + totalDaysInMonth
        let totalCells = ((rawCellCount + 6) / 7) * 7
        
        guard let gridStartDate = calendar.date(byAdding: .day, value: -leadingPadding, to: firstOfMonth) else {
            return []
        }
        
        let todayKey = Self.dayKey(for: now(), calendar: calendar)
        let displayedMonthNumber = calendar.component(.month, from: firstOfMonth)
        let displayedYear = calendar.component(.year, from: firstOfMonth)
        
        let sessionsByDay = Dictionary(grouping: sessions) { Self.dayKey(for: $0.startTime, calendar: calendar) }
        let plannedByDay = Dictionary(grouping: plannedWorkouts) { $0.dayKey }
        
        var allCells: [CalendarDayCellModel] = []
        allCells.reserveCapacity(totalCells)
        
        for offset in 0..<totalCells {
            guard let cellDate = calendar.date(byAdding: .day, value: offset, to: gridStartDate) else { continue }
            let key = Self.dayKey(for: cellDate, calendar: calendar)
            let daySessions = sessionsByDay[key] ?? []
            let dayPlanned = plannedByDay[key] ?? []
            let cellMonth = calendar.component(.month, from: cellDate)
            let cellYear = calendar.component(.year, from: cellDate)
            
            allCells.append(CalendarDayCellModel(
                dayKey: key,
                date: cellDate,
                dayNumber: calendar.component(.day, from: cellDate),
                isInDisplayedMonth: cellMonth == displayedMonthNumber && cellYear == displayedYear,
                isToday: key == todayKey,
                isSelected: key == selectedDayKey,
                completedCount: daySessions.count,
                plannedCount: dayPlanned.count,
                completedTSS: daySessions.compactMap(\.tss).reduce(0.0, +),
                plannedTSS: dayPlanned.compactMap(\.plannedTSS).reduce(0.0, +)
            ))
        }
        
        var weeks: [CalendarWeekSummary] = []
        for weekStart in stride(from: 0, to: allCells.count, by: 7) {
            let slice = Array(allCells[weekStart..<min(weekStart + 7, allCells.count)])
            guard let firstDay = slice.first else { continue }
            var completedCount = 0
            var completedDuration = 0.0
            var completedTSS = 0.0
            var plannedCount = 0
            var plannedTSS = 0.0
            
            for cell in slice {
                let daySessions = sessionsByDay[cell.dayKey] ?? []
                completedCount += daySessions.count
                completedDuration += daySessions.reduce(0.0) { $0 + $1.durationSeconds }
                completedTSS += cell.completedTSS
                plannedCount += cell.plannedCount
                plannedTSS += cell.plannedTSS
            }
            
            weeks.append(CalendarWeekSummary(
                id: firstDay.dayKey,
                days: slice,
                completedCount: completedCount,
                completedDurationSeconds: completedDuration,
                completedTSS: completedTSS,
                plannedCount: plannedCount,
                plannedTSS: plannedTSS
            ))
        }
        return weeks
    }
    
    // MARK: - Intervals.icu Sync & Actions
    
    /// Downloads planned workouts from Intervals.icu covering the visible calendar month (plus 7-day buffer on each side).
    public func syncDisplayedMonth() async {
        guard let apiKey = settings.intervalsApiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            intervalsSyncError = IntervalsICUError.notConfigured.localizedDescription
            return
        }
        guard !isSyncingIntervals else { return }
        
        isSyncingIntervals = true
        intervalsSyncError = nil
        defer { isSyncingIntervals = false }
        
        let rangeStart = calendar.date(byAdding: .day, value: -7, to: displayedMonth) ?? displayedMonth
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: displayedMonth) ?? displayedMonth
        let rangeEnd = calendar.date(byAdding: .day, value: 7, to: nextMonth) ?? nextMonth
        
        let startKey = Self.dayKey(for: rangeStart, calendar: calendar)
        let endKey = Self.dayKey(for: rangeEnd, calendar: calendar)
        
        do {
            let fetched = try await intervalsClient.fetchPlannedWorkouts(
                fromDayKey: startKey,
                toDayKey: endKey,
                apiKey: apiKey,
                athleteID: settings.intervalsAthleteID
            )
            plannedStore.replaceWorkouts(fetched, inDayRange: startKey, to: endKey, syncedAt: now())
        } catch {
            intervalsSyncError = error.localizedDescription
        }
    }
    
    /// Resolves a planned workout's `.zwo` payload (downloading on demand if not embedded) into a `StructuredWorkout`.
    public func resolveStructuredWorkout(for planned: IntervalsPlannedWorkout) async throws -> StructuredWorkout {
        if let parsed = planned.parsedStructuredWorkout(userFTP: settings.userFTP) {
            return parsed
        }
        
        guard let apiKey = settings.intervalsApiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            throw IntervalsICUError.notConfigured
        }
        
        let downloaded = try await intervalsClient.downloadWorkoutData(
            eventID: planned.id,
            apiKey: apiKey,
            athleteID: settings.intervalsAthleteID
        )
        let updated = IntervalsPlannedWorkout(
            id: planned.id,
            dayKey: planned.dayKey,
            startDateLocal: planned.startDateLocal,
            name: planned.name,
            description: planned.description,
            sportType: planned.sportType,
            movingTimeSeconds: planned.movingTimeSeconds,
            plannedTSS: planned.plannedTSS,
            workoutFileName: planned.workoutFileName ?? "\(planned.name).zwo",
            rawZWOData: downloaded
        )
        plannedStore.update(updated)
        
        guard let parsed = updated.parsedStructuredWorkout(userFTP: settings.userFTP) else {
            throw IntervalsICUError.missingWorkoutFile
        }
        return parsed
    }
    
    /// Loads a planned Intervals.icu workout directly into the Workout Player.
    public func loadPlannedWorkoutIntoPlayer(_ planned: IntervalsPlannedWorkout) async {
        guard !loadingPlannedIDs.contains(planned.id) else { return }
        loadingPlannedIDs.insert(planned.id)
        intervalsSyncError = nil
        defer { loadingPlannedIDs.remove(planned.id) }
        
        do {
            let workout = try await resolveStructuredWorkout(for: planned)
            onLoadPlannedWorkout?(workout)
        } catch {
            intervalsSyncError = error.localizedDescription
        }
    }
    
    /// Saves a planned Intervals.icu workout into the athlete's permanent local Workout Library.
    public func savePlannedWorkoutToLibrary(_ planned: IntervalsPlannedWorkout) async {
        guard !loadingPlannedIDs.contains(planned.id) else { return }
        loadingPlannedIDs.insert(planned.id)
        intervalsSyncError = nil
        defer { loadingPlannedIDs.remove(planned.id) }
        
        do {
            let workout = try await resolveStructuredWorkout(for: planned)
            (workoutRepository ?? WorkoutRepository.shared).add(workout)
            savedPlannedIDs.insert(planned.id)
            actionFeedbackMessage = "Saved \"\(workout.name)\" to Library"
        } catch {
            intervalsSyncError = error.localizedDescription
        }
    }
    
    /// Uploads the preferred exported `.FIT` (or `.TCX`) file for a historical ride to Intervals.icu.
    public func uploadSessionToIntervals(_ session: RecordedSessionSummary) async {
        guard !uploadingSessionIDs.contains(session.id) else { return }
        guard let apiKey = settings.intervalsApiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            uploadErrors[session.id] = IntervalsICUError.notConfigured.localizedDescription
            return
        }
        
        let catalog = SessionExportFile.catalog(from: fileURLs(for: session))
        guard let file = SessionExportFile.preferredGarminFile(from: catalog) else {
            uploadErrors[session.id] = IntervalsICUError.unreadableActivityFile.localizedDescription
            return
        }
        
        uploadingSessionIDs.insert(session.id)
        uploadErrors.removeValue(forKey: session.id)
        defer { uploadingSessionIDs.remove(session.id) }
        
        do {
            _ = try await intervalsClient.uploadActivity(
                fileURL: file.url,
                name: session.workoutName,
                description: "Recorded with Fitness Device Lab",
                externalID: session.id.uuidString,
                apiKey: apiKey,
                athleteID: settings.intervalsAthleteID
            )
            uploadedSessionIDs.insert(session.id)
        } catch {
            uploadErrors[session.id] = error.localizedDescription
        }
    }
    
    public func openSettings() {
        onOpenSettings?()
    }
    
    // MARK: - Existing History Helpers
    
    public func fileURLs(for session: RecordedSessionSummary) -> [URL] {
        historyStore.existingFileURLs(for: session)
    }
    
    public func openComparison(for session: RecordedSessionSummary) {
        selectedComparisonArchive = historyStore.loadDualArchive(for: session)
    }
    
    public func delete(_ session: RecordedSessionSummary) {
        historyStore.delete(session)
        if sessionToDelete?.id == session.id {
            sessionToDelete = nil
        }
    }
    
    public func makeComparisonRecorders(from archive: DualTrackpointArchive) -> (SessionRecorder, SessionRecorder) {
        let recA = SessionRecorder(settings: settings)
        let recB = SessionRecorder(settings: settings)
        recA.trackpoints = archive.pointsA
        recB.trackpoints = archive.pointsB
        return (recA, recB)
    }
    
    public func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(round(seconds)))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
    
    public func formatCompactHoursMinutes(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int(round(seconds / 60.0)))
        let hrs = totalMinutes / 60
        let mins = totalMinutes % 60
        if hrs > 0 {
            return "\(hrs)h \(mins)m"
        }
        return "\(mins)m"
    }
    
    public func formatDistance(_ meters: Double?) -> String {
        guard let meters else { return "--" }
        let formatted = DataFieldType.distance.format(meters, unitSystem: settings.unitSystem)
        return "\(formatted) \(DataFieldType.distance.unit(for: settings.unitSystem))"
    }
    
    private func date(fromDayKey key: String) -> Date? {
        IntervalsICUService.parseLocalStartDate(key, calendar: calendar)?.date
    }
}
