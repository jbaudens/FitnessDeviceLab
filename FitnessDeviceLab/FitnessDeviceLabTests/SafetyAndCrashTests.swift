import Testing
import Foundation
@testable import FitnessDeviceLab

@MainActor
struct SafetyAndCrashTests {
    
    // MARK: - PowerComparisonEngine
    
    @Test func testPowerComparisonFewerThanWindowSizePointsDoesNotCrash() {
        let now = Date()
        let shortPoints = (0..<3).map { i in
            ComparisonPoint(
                timestamp: now.addingTimeInterval(Double(i)),
                elapsedSeconds: Double(i),
                powerA: 200,
                powerB: 195
            )
        }
        
        let intervals = PowerComparisonEngine.detectIntervals(in: shortPoints)
        #expect(intervals.isEmpty)
        
        let summary = PowerComparisonEngine.summarize(points: shortPoints)
        #expect(summary.totalPoints == 3)
        #expect(summary.detectedIntervals.isEmpty)
        #expect(summary.avgPowerA == 200)
        #expect(summary.avgPowerB == 195)
    }
    
    @Test func testPowerComparisonEmptyAndNonOverlappingSeries() {
        let now = Date()
        let pointsA = (0..<10).map { Trackpoint(time: now.addingTimeInterval(Double($0)), power: 200) }
        let pointsB = (20..<30).map { Trackpoint(time: now.addingTimeInterval(Double($0)), power: 200) }
        
        let aligned = PowerComparisonEngine.alignAndCompare(pointsA: pointsA, pointsB: pointsB)
        #expect(aligned.isEmpty)
        
        let summary = PowerComparisonEngine.summarize(points: aligned)
        #expect(summary.totalPoints == 0)
        #expect(summary.detectedIntervals.isEmpty)
    }
    
    @Test func testPowerComparisonZeroPowerDoesNotProduceNaNOrInfinity() {
        let now = Date()
        var points: [ComparisonPoint] = []
        // 20s coasting at 0W, then 20s at 250W
        for i in 0..<40 {
            let p = i < 20 ? 0 : 250
            points.append(ComparisonPoint(
                timestamp: now.addingTimeInterval(Double(i)),
                elapsedSeconds: Double(i),
                powerA: p,
                powerB: p
            ))
        }
        
        let intervals = PowerComparisonEngine.detectIntervals(in: points)
        #expect(!intervals.isEmpty)
        for interval in intervals {
            #expect(interval.percentDelta.isFinite)
            #expect(interval.avgPowerA.isFinite)
            #expect(interval.avgPowerB.isFinite)
        }
        
        let zeroInterval = DetectedInterval(startSeconds: 0, endSeconds: 20, duration: 20, avgPowerA: 10, avgPowerB: 0)
        #expect(zeroInterval.percentDelta == 0)
    }
    
    @Test func testPowerComparisonAlignAndCompareMatchesAlignedSeries() {
        let now = Date()
        let pointsA = (0..<25).map { i in
            Trackpoint(time: now.addingTimeInterval(Double(i)), power: i < 10 ? 150 : 300)
        }
        let pointsB = (0..<25).map { i in
            Trackpoint(time: now.addingTimeInterval(Double(i)), power: i < 10 ? 148 : 295)
        }
        
        let aligned = PowerComparisonEngine.alignAndCompare(pointsA: pointsA, pointsB: pointsB)
        #expect(aligned.count == 25)
        #expect(aligned.first?.powerA == 150)
        #expect(aligned.first?.powerB == 148)
        #expect(aligned.last?.powerA == 300)
        #expect(aligned.last?.powerB == 295)
    }
    
    // MARK: - LibraryViewModel Sorting & Duplication
    
    @Test func testLibraryDescendingSortWithEqualKeysDoesNotCrash() {
        let storageKey = "com.fitnessdevicelab.tests.sort.\(UUID().uuidString)"
        let defaults = UserDefaults.standard
        defer { defaults.removeObject(forKey: storageKey) }
        
        let repo = WorkoutRepository.createForTesting(storageKey: storageKey, userDefaults: defaults)
        // Add many workouts with identical durations and intensities to stress strict weak ordering
        for i in 0..<30 {
            repo.add(StructuredWorkout(
                name: "Equal Workout \(i % 5)",
                description: "Duplicate metrics",
                steps: [WorkoutStep(duration: 600, targetPowerPercent: 0.75)]
            ))
        }
        
        let settings = SettingsManager()
        let timer = SessionTimer()
        let errorManager = ErrorManager()
        let sessionManager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: timer,
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        let nav = NavigationManager()
        let vm = LibraryViewModel(repository: repo, workoutManager: sessionManager, settings: settings, navigationManager: nav)
        
        vm.sortAscending = false
        for order in LibraryViewModel.SortOrder.allCases {
            vm.sortOrder = order
            let result = vm.filteredWorkouts
            #expect(result.count == repo.allWorkouts.count)
        }
    }
    
    @Test func testDuplicateWorkoutRegeneratesStepIDs() {
        let storageKey = "com.fitnessdevicelab.tests.dup.\(UUID().uuidString)"
        let defaults = UserDefaults.standard
        defer { defaults.removeObject(forKey: storageKey) }
        
        let repo = WorkoutRepository.createForTesting(storageKey: storageKey, userDefaults: defaults)
        let original = StructuredWorkout(
            name: "Original",
            description: "Desc",
            steps: [
                WorkoutStep(duration: 300, targetPowerPercent: 0.6),
                WorkoutStep(duration: 600, targetPowerPercent: 0.9)
            ]
        )
        repo.add(original)
        
        let settings = SettingsManager()
        let timer = SessionTimer()
        let errorManager = ErrorManager()
        let sessionManager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: timer,
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        let vm = LibraryViewModel(repository: repo, workoutManager: sessionManager, settings: settings, navigationManager: NavigationManager())
        
        vm.duplicateWorkout(original)
        let copy = repo.allWorkouts.first(where: { $0.name == "Original (Copy)" })
        #expect(copy != nil)
        #expect(copy?.steps.count == original.steps.count)
        if let copy {
            let originalIDs = Set(original.steps.map(\.id))
            let copyIDs = Set(copy.steps.map(\.id))
            #expect(originalIDs.isDisjoint(with: copyIDs))
        }
    }
    
    // MARK: - WorkoutPhysicsEngine
    
    @Test func testWorkoutPhysicsZeroDurationDoesNotReturnNaN() {
        let zeroSteps = [WorkoutStep(duration: 0, targetPowerPercent: 0.8)]
        let avg = WorkoutPhysicsEngine.calculateAverageIntensity(for: zeroSteps)
        #expect(avg == 0)
        #expect(avg.isFinite)
    }
    
    // MARK: - FitEncoder Clamping
    
    @Test func testFitEncoderClampsOutOfRangeLapPower() throws {
        let start = Date()
        let trackpoints = [
            Trackpoint(time: start, hr: 150, power: -100, cadence: 90),
            Trackpoint(time: start.addingTimeInterval(1), hr: 152, power: 90000, cadence: 92)
        ]
        var lap = Lap(index: 0, startTime: start, type: .work)
        lap.endTime = start.addingTimeInterval(2)
        lap.activeDuration = 2
        
        let encoder = FitEncoder()
        let data = try encoder.encode(
            trackpoints: trackpoints,
            laps: [lap],
            hrSource: nil,
            powerSource: nil,
            userFTP: 250,
            userWeight: 75
        )
        #expect(data.count > 100)
    }
    
    // MARK: - SettingsManager Positive Bounds
    
    @Test func testSettingsManagerClampsNonPositiveValues() {
        let settings = SettingsManager()
        let savedFTP = settings.userFTP
        let savedWeight = settings.userWeight
        let savedLTHR = settings.userLTHR
        let savedMaxHR = settings.maxHR
        let savedFTPAlt = settings.ftpAltitude
        defer {
            settings.setUserFTP(savedFTP)
            settings.setUserWeight(savedWeight)
            settings.setUserLTHR(savedLTHR)
            settings.setMaxHR(savedMaxHR)
            settings.setFTPAltitude(savedFTPAlt)
        }
        
        settings.setUserFTP(0)
        settings.setUserWeight(-10)
        settings.setUserLTHR(0)
        settings.setMaxHR(-5)
        settings.setFTPAltitude(-100)
        
        #expect(settings.userFTP >= 1.0)
        #expect(settings.userWeight >= 1.0)
        #expect(settings.userLTHR >= 1)
        #expect(settings.maxHR >= 1)
        #expect(settings.ftpAltitude >= 0.0)
    }
}
