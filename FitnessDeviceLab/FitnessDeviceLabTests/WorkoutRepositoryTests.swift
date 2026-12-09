import Testing
import Foundation
@testable import FitnessDeviceLab

@Suite("WorkoutRepository")
@MainActor
struct WorkoutRepositoryTests {
    
    @Test func seedingOnFirstRunLoadsAndSortsDefaultWorkouts() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let repository = WorkoutRepository.createForTesting(storageKey: "workouts", userDefaults: defaults)
        
        #expect(!repository.allWorkouts.isEmpty)
        #expect(repository.allWorkouts.count == DefaultWorkouts.all.count)
        let names = repository.allWorkouts.map(\.name)
        #expect(names == names.sorted())
    }
    
    @Test func crudOperationsPersistAcrossReloads() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let storageKey = "workouts"
        let repository = WorkoutRepository.createForTesting(storageKey: storageKey, userDefaults: defaults)
        let originalCount = repository.allWorkouts.count
        
        let newWorkout = StructuredWorkout(
            name: "AAA Custom Workout",
            description: "Test Description",
            steps: [WorkoutStep(duration: 60, targetPowerPercent: 0.5, type: .work)]
        )
        
        repository.add(newWorkout)
        #expect(repository.allWorkouts.count == originalCount + 1)
        
        let updatedWorkout = StructuredWorkout(
            id: newWorkout.id,
            name: "AAA Updated Name",
            description: "Updated Description",
            steps: newWorkout.steps
        )
        repository.update(updatedWorkout)
        #expect(repository.allWorkouts.first(where: { $0.id == newWorkout.id })?.name == "AAA Updated Name")
        
        // Reload from persisted UserDefaults and verify durability
        let reloaded = WorkoutRepository.createForTesting(storageKey: storageKey, userDefaults: defaults)
        #expect(reloaded.allWorkouts.first(where: { $0.id == newWorkout.id })?.name == "AAA Updated Name")
        
        reloaded.delete(updatedWorkout)
        #expect(reloaded.allWorkouts.count == originalCount)
        #expect(reloaded.allWorkouts.first(where: { $0.id == newWorkout.id }) == nil)
    }
    
    @Test func deleteAtOffsetsAndWorkoutsByZone() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let repository = WorkoutRepository.createForTesting(storageKey: "workouts", userDefaults: defaults)
        let initialCount = repository.allWorkouts.count
        let firstID = repository.allWorkouts[0].id
        
        repository.delete(at: IndexSet(integer: 0))
        #expect(repository.allWorkouts.count == initialCount - 1)
        #expect(!repository.allWorkouts.contains(where: { $0.id == firstID }))
        
        let grouped = repository.workoutsByZone
        let flattenedCount = grouped.values.reduce(0) { $0 + $1.count }
        #expect(flattenedCount == repository.allWorkouts.count)
    }
    
    @Test func corruptPersistedDataFallsBackToDefaultWorkouts() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let storageKey = "workouts"
        defaults.set(Data("not valid json".utf8), forKey: storageKey)
        
        let repository = WorkoutRepository.createForTesting(storageKey: storageKey, userDefaults: defaults)
        #expect(repository.allWorkouts.count == DefaultWorkouts.all.count)
    }
}
