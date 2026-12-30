import Testing
import Foundation
@testable import FitnessDeviceLab

@Suite("Workout File I/O, Persistence & Custom Profiles")
@MainActor
struct WorkoutIOAndProfilesTests {
    
    // MARK: - Helpers
    
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkoutIOAndProfilesTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    
    // MARK: - ZWO Parsing & Round-Trip
    
    @Test func zwoParsesWarmupIntervalsSteadyFreeRideAndCooldown() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <workout_file>
            <author>Coach</author>
            <name>VO2 &amp; Cadence Lab</name>
            <description>3x3m @ 115% &lt;FTP&gt; with 95 rpm</description>
            <sportType>bike</sportType>
            <workout>
                <Warmup Duration="600" PowerLow="0.45" PowerHigh="0.75" Cadence="85"/>
                <IntervalsT Repeat="3" OnDuration="180" OffDuration="120" OnPower="1.15" OffPower="0.50" Cadence="95" CadenceResting="80"/>
                <SteadyState duration="300" power="0.80"/>
                <FreeRide Duration="120"/>
                <Cooldown Duration="300" PowerLow="0.65" PowerHigh="0.40"/>
            </workout>
        </workout_file>
        """
        
        let workout = try WorkoutFileCodec.parse(data: Data(xml.utf8), fileName: "vo2.zwo")
        
        #expect(workout.name == "VO2 & Cadence Lab")
        #expect(workout.description == "3x3m @ 115% <FTP> with 95 rpm")
        // 1 warmup + (3 * 2 intervals) + 1 steady + 1 freeride + 1 cooldown = 10 steps
        #expect(workout.steps.count == 10)
        
        // Warmup ramp
        #expect(workout.steps[0].type == .warmup)
        #expect(workout.steps[0].duration == 600)
        #expect(workout.steps[0].targetPowerPercent == 0.45)
        #expect(workout.steps[0].endTargetPowerPercent == 0.75)
        #expect(workout.steps[0].targetCadence == 85)
        
        // First interval work + recovery pair
        #expect(workout.steps[1].type == .work)
        #expect(workout.steps[1].duration == 180)
        #expect(workout.steps[1].targetPowerPercent == 1.15)
        #expect(workout.steps[1].targetCadence == 95)
        
        #expect(workout.steps[2].type == .recovery)
        #expect(workout.steps[2].duration == 120)
        #expect(workout.steps[2].targetPowerPercent == 0.50)
        #expect(workout.steps[2].targetCadence == 80)
        
        // Lowercase SteadyState
        #expect(workout.steps[7].duration == 300)
        #expect(workout.steps[7].targetPowerPercent == 0.80)
        
        // FreeRide (no power target)
        #expect(workout.steps[8].duration == 120)
        #expect(workout.steps[8].targetPowerPercent == nil)
        
        // Cooldown ramp down
        #expect(workout.steps[9].type == .cooldown)
        #expect(workout.steps[9].targetPowerPercent == 0.65)
        #expect(workout.steps[9].endTargetPowerPercent == 0.40)
    }
    
    @Test func zwoExportAndReimportRoundTripPreservesStructure() throws {
        let original = StructuredWorkout(
            name: "Threshold Progression & Ramps",
            description: "Warmup, ramp, steady, freeride, cooldown",
            steps: [
                WorkoutStep(duration: 300, targetPowerPercent: 0.50, endTargetPowerPercent: 0.75, type: .warmup, targetCadence: 88),
                WorkoutStep(duration: 240, targetPowerPercent: 0.85, endTargetPowerPercent: 1.05, type: .work, targetCadence: 92),
                WorkoutStep(duration: 600, targetPowerPercent: 0.95, type: .work, targetCadence: 90),
                WorkoutStep(duration: 180, targetPowerPercent: nil, type: .work),
                WorkoutStep(duration: 300, targetPowerPercent: 0.60, endTargetPowerPercent: 0.40, type: .cooldown)
            ]
        )
        
        let encoded = WorkoutFileCodec.exportZWO(original)
        let decoded = try WorkoutFileCodec.parse(data: encoded, fileName: "threshold.zwo")
        
        #expect(decoded.name == original.name)
        #expect(decoded.description == original.description)
        #expect(decoded.steps.count == original.steps.count)
        #expect(decoded.totalDuration == original.totalDuration)
        
        for (expected, actual) in zip(original.steps, decoded.steps) {
            #expect(actual.duration == expected.duration)
            #expect(actual.targetCadence == expected.targetCadence)
            if let expStart = expected.targetPowerPercent, let actStart = actual.targetPowerPercent {
                #expect(abs(expStart - actStart) < 0.0005)
            } else {
                #expect(expected.targetPowerPercent == nil && actual.targetPowerPercent == nil)
            }
            if let expEnd = expected.endTargetPowerPercent, let actEnd = actual.endTargetPowerPercent {
                #expect(abs(expEnd - actEnd) < 0.0005)
            }
        }
    }
    
    // MARK: - MRC & ERG Parsing & Round-Trip
    
    @Test func mrcExportAndReimportPreservesRampsAndSteadyIntervals() throws {
        let original = StructuredWorkout(
            name: "Sweet Spot Builder",
            description: "2x10m @ 90% FTP",
            steps: [
                WorkoutStep(duration: 600, targetPowerPercent: 0.50, endTargetPowerPercent: 0.75, type: .warmup),
                WorkoutStep(duration: 600, targetPowerPercent: 0.90, type: .work),
                WorkoutStep(duration: 300, targetPowerPercent: 0.50, type: .recovery),
                WorkoutStep(duration: 600, targetPowerPercent: 0.90, type: .work),
                WorkoutStep(duration: 300, targetPowerPercent: 0.65, endTargetPowerPercent: 0.45, type: .cooldown)
            ]
        )
        
        let mrcData = WorkoutFileCodec.exportMRC(original)
        let decoded = try WorkoutFileCodec.parse(data: mrcData, fileName: "sweet_spot.mrc")
        
        #expect(decoded.description == "2x10m @ 90% FTP")
        #expect(decoded.steps.count == 5)
        #expect(decoded.totalDuration == original.totalDuration)
        #expect(decoded.steps[0].type == .warmup)
        #expect(decoded.steps[0].isRamp == true)
        #expect(decoded.steps[1].type == .work)
        #expect(abs((decoded.steps[1].targetPowerPercent ?? 0) - 0.90) < 0.005)
        #expect(decoded.steps[2].type == .recovery)
        #expect(decoded.steps[4].type == .cooldown)
    }
    
    @Test func ergParsesAbsoluteWattsUsingHeaderOrUserFTP() throws {
        let ergWithHeaderFTP = """
        [COURSE HEADER]
        VERSION = 2
        DESCRIPTION = Wattage Test
        FILE NAME = Wattage_Test.erg
        FTP = 300
        MINUTES WATTS
        [END COURSE HEADER]
        [COURSE DATA]
        0.00 150
        5.00 150
        5.00 300
        15.00 300
        [END COURSE DATA]
        """
        
        let parsedHeader = try WorkoutFileCodec.parse(
            data: Data(ergWithHeaderFTP.utf8),
            fileName: "Wattage_Test.erg",
            userFTP: 250
        )
        #expect(parsedHeader.name == "Wattage_Test")
        #expect(parsedHeader.steps.count == 2)
        // Uses header FTP (300W): 150W = 50%, 300W = 100%
        #expect(abs((parsedHeader.steps[0].targetPowerPercent ?? 0) - 0.50) < 0.001)
        #expect(abs((parsedHeader.steps[1].targetPowerPercent ?? 0) - 1.00) < 0.001)
        
        // Without header FTP, falls back to userFTP (200W)
        let ergWithoutHeaderFTP = """
        [COURSE HEADER]
        MINUTES WATTS
        [END COURSE HEADER]
        [COURSE DATA]
        0.0 200
        10.0 200
        [END COURSE DATA]
        """
        let parsedUserFTP = try WorkoutFileCodec.parse(
            data: Data(ergWithoutHeaderFTP.utf8),
            fileName: "FTP_Fallback.erg",
            userFTP: 200
        )
        #expect(parsedUserFTP.steps.count == 1)
        #expect(abs((parsedUserFTP.steps[0].targetPowerPercent ?? 0) - 1.00) < 0.001)
    }
    
    @Test func codecRejectsMalformedOrEmptyInputs() {
        #expect(throws: WorkoutFileCodecError.unsupportedFormat("json")) {
            _ = try WorkoutFileCodec.parse(data: Data("{\"hello\": 1}".utf8), fileName: "bad.json")
        }
        
        let emptyZWO = "<workout_file><name>Empty</name><workout></workout></workout_file>"
        #expect(throws: WorkoutFileCodecError.emptyWorkout) {
            _ = try WorkoutFileCodec.parse(data: Data(emptyZWO.utf8), fileName: "empty.zwo")
        }
        
        let brokenXML = "<workout_file><workout><SteadyState"
        do {
            _ = try WorkoutFileCodec.parse(data: Data(brokenXML.utf8), fileName: "broken.zwo")
            Issue.record("Expected invalidXML error for malformed XML")
        } catch let error as WorkoutFileCodecError {
            if case .invalidXML = error {
                // Expected
            } else {
                Issue.record("Expected .invalidXML, got \(error)")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        
        let badMRC = "[COURSE DATA]\nnot_a_number abc\n[END COURSE DATA]"
        do {
            _ = try WorkoutFileCodec.parse(data: Data(badMRC.utf8), fileName: "bad.mrc")
            Issue.record("Expected invalidCourseData error")
        } catch let error as WorkoutFileCodecError {
            if case .invalidCourseData = error {
                // Expected
            } else {
                Issue.record("Expected .invalidCourseData, got \(error)")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
    
    // MARK: - LibraryViewModel File Import
    
    @Test func libraryViewModelImportsWorkoutFileIntoRepository() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        
        let workoutsURL = dir.appendingPathComponent("workouts.json")
        let repo = WorkoutRepository.createForTesting(fileURL: workoutsURL)
        let settings = MockSettingsProvider()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(autoStartSystemTimer: false),
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: ErrorManager()
        )
        let vm = LibraryViewModel(
            repository: repo,
            workoutManager: manager,
            settings: settings,
            navigationManager: NavigationManager()
        )
        
        let zwoFile = dir.appendingPathComponent("ImportedTempo.zwo")
        let zwo = """
        <workout_file>
            <name>Imported Tempo</name>
            <description>20m steady tempo</description>
            <workout><SteadyState Duration="1200" Power="0.82"/></workout>
        </workout_file>
        """
        try Data(zwo.utf8).write(to: zwoFile)
        
        let countBefore = repo.allWorkouts.count
        let imported = try vm.importWorkout(from: zwoFile)
        
        #expect(imported.name == "Imported Tempo")
        #expect(repo.allWorkouts.count == countBefore + 1)
        #expect(repo.allWorkouts.contains(where: { $0.id == imported.id }))
    }
    
    // MARK: - File-Backed WorkoutRepository & Migration
    
    @Test func fileBackedWorkoutRepositoryPersistsAndMigratesFromUserDefaults() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let legacyKey = "com.fitnessdevicelab.workouts.legacy"
        let legacyWorkout = StructuredWorkout(
            name: "AAA Legacy Migrated Ride",
            description: "Stored in UserDefaults before PR 5",
            steps: [WorkoutStep(duration: 900, targetPowerPercent: 0.72, type: .work)]
        )
        let encodedLegacy = try JSONEncoder().encode([legacyWorkout])
        defaults.set(encodedLegacy, forKey: legacyKey)
        
        let fileURL = dir.appendingPathComponent("workouts.json")
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
        
        // First load migrates legacy UserDefaults -> workouts.json and clears legacy key
        let repo = WorkoutRepository.createForTesting(
            fileURL: fileURL,
            legacyStorageKey: legacyKey,
            userDefaults: defaults
        )
        #expect(repo.allWorkouts.count == 1)
        #expect(repo.allWorkouts.first?.id == legacyWorkout.id)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))
        #expect(defaults.data(forKey: legacyKey) == nil)
        
        // Adding a workout persists atomically to disk and survives reload
        let added = StructuredWorkout(
            name: "BBB Disk Persisted Ride",
            description: "Saved directly to JSON",
            steps: [WorkoutStep(duration: 600, targetPowerPercent: 0.88, type: .work)]
        )
        repo.add(added)
        
        let reloaded = WorkoutRepository.createForTesting(
            fileURL: fileURL,
            legacyStorageKey: legacyKey,
            userDefaults: defaults
        )
        #expect(reloaded.allWorkouts.count == 2)
        #expect(reloaded.allWorkouts.contains(where: { $0.id == added.id }))
    }
    
    @Test func fileBackedWorkoutRepositoryRecoversFromCorruptDiskFile() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("workouts.json")
        try Data("{corrupt json".utf8).write(to: fileURL)
        
        let repo = WorkoutRepository.createForTesting(fileURL: fileURL)
        #expect(repo.allWorkouts.count == DefaultWorkouts.all.count)
    }
    
    // MARK: - Customizable ActivityProfileRepository
    
    @Test func activityProfileRepositoryCRUDPersistenceAndLastProfileGuard() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("profiles.json")
        
        let repo = ActivityProfileRepository.createForTesting(fileURL: fileURL)
        #expect(repo.profiles.count == 2)
        #expect(repo.profiles[0].id == ActivityProfile.defaultProfileID)
        #expect(repo.profiles[1].id == ActivityProfile.dfaAnalysisProfileID)
        
        // Create custom profile
        let custom = ActivityProfile(
            name: "TT Aero Lab",
            iconName: "gauge.with.needle",
            colorName: "teal",
            pages: [
                DataPage(title: "Aero Pacing", fields: [.power10s, .slPower10s, .cadence, .powerBalance])
            ],
            graphs: [.workout]
        )
        repo.add(custom)
        #expect(repo.profiles.count == 3)
        
        // Update existing profile (including mid-ride pinned/ride/lap metric edits)
        var edited = custom
        edited.name = "TT Aero Pro"
        edited.pinnedMetrics = [.power3s, .currentHR, .speed, .powerBalance]
        edited.rideAnalyticsFields = [.avgPower, .normalizedPower, .rideAvgPowerDelta]
        edited.lapAnalyticsFields = [.lapAvgPower, .lapAvgSpeed, .lapAvgPowerDelta]
        edited.graphs = [.workout, .dfaAlpha1]
        repo.update(edited)
        
        // Duplicate profile
        let duplicated = repo.duplicate(edited)
        #expect(duplicated.name == "TT Aero Pro (Copy)")
        #expect(duplicated.id != edited.id)
        #expect(duplicated.pinnedMetrics == edited.pinnedMetrics)
        #expect(duplicated.rideAnalyticsFields == edited.rideAnalyticsFields)
        #expect(duplicated.lapAnalyticsFields == edited.lapAnalyticsFields)
        #expect(repo.profiles.count == 4)
        
        // Reload from disk and confirm all changes persisted
        let reloaded = ActivityProfileRepository.createForTesting(fileURL: fileURL)
        #expect(reloaded.profiles.count == 4)
        let persistedEdited = reloaded.profiles.first(where: { $0.id == custom.id })
        #expect(persistedEdited?.name == "TT Aero Pro")
        #expect(persistedEdited?.pinnedMetrics == [.power3s, .currentHR, .speed, .powerBalance])
        #expect(persistedEdited?.rideAnalyticsFields == [.avgPower, .normalizedPower, .rideAvgPowerDelta])
        #expect(persistedEdited?.lapAnalyticsFields == [.lapAvgPower, .lapAvgSpeed, .lapAvgPowerDelta])
        #expect(persistedEdited?.graphs == [.workout, .dfaAlpha1])
        
        // Delete down to 1 profile, then verify last profile cannot be deleted
        while reloaded.profiles.count > 1 {
            let deleted = reloaded.delete(reloaded.profiles[reloaded.profiles.count - 1])
            #expect(deleted == true)
        }
        #expect(reloaded.profiles.count == 1)
        let blocked = reloaded.delete(reloaded.profiles[0])
        #expect(blocked == false)
        #expect(reloaded.profiles.count == 1)
        
        // Reset restores built-in defaults
        reloaded.resetToDefaults()
        #expect(reloaded.profiles.count == 2)
        #expect(reloaded.profiles[0].name == "Cycling")
    }
}
