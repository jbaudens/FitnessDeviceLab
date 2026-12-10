import Foundation
import Observation
import SwiftUI

@Observable
public class LibraryViewModel {
    private let repository: WorkoutRepository
    private let workoutManager: WorkoutSessionManager
    private let navigationManager: NavigationManager
    public let settings: SettingsProvider
    
    public var searchText = ""
    public var selectedZoneFilter: WorkoutZone? = nil
    public var selectedMetricFilter: MetricFilter? = nil
    public var sortOrder: SortOrder = .name
    public var sortAscending: Bool = true
    
    public enum MetricFilter: String, CaseIterable, Identifiable {
        case power = "Power Only"
        case heartRate = "HR Only"
        case hybrid = "Hybrid"
        public var id: String { rawValue }
    }
    
    public enum SortOrder: String, CaseIterable, Identifiable {
        case name = "Name"
        case duration = "Duration"
        case intensity = "Intensity"
        public var id: String { rawValue }
    }
    
    public init(repository: WorkoutRepository, workoutManager: WorkoutSessionManager, settings: SettingsProvider, navigationManager: NavigationManager) {
        self.repository = repository
        self.workoutManager = workoutManager
        self.settings = settings
        self.navigationManager = navigationManager
    }
    
    public var filteredWorkouts: [StructuredWorkout] {
        var workouts = repository.allWorkouts
        
        // Search
        if !searchText.isEmpty {
            workouts = workouts.filter { 
                $0.name.localizedCaseInsensitiveContains(searchText) || 
                $0.description.localizedCaseInsensitiveContains(searchText) 
            }
        }
        
        // Zone Filter
        if let zone = selectedZoneFilter {
            workouts = workouts.filter { $0.primaryZone == zone }
        }
        
        // Metric Filter
        if let filter = selectedMetricFilter {
            workouts = workouts.filter { workout in
                switch filter {
                case .power:
                    return workout.hasPower && !workout.hasHR
                case .heartRate:
                    return workout.hasHR && !workout.hasPower
                case .hybrid:
                    return workout.isHybrid
                }
            }
        }
        
        // Sort
        let order = sortOrder
        let ascending = sortAscending
        
        workouts.sort { a, b in
            switch order {
            case .name:
                if a.name == b.name { return a.id.uuidString < b.id.uuidString }
                return ascending ? (a.name < b.name) : (a.name > b.name)
            case .duration:
                if a.totalDuration == b.totalDuration { return a.name < b.name }
                return ascending ? (a.totalDuration < b.totalDuration) : (a.totalDuration > b.totalDuration)
            case .intensity:
                let ifA = a.intensityFactor
                let ifB = b.intensityFactor
                if ifA == ifB { return a.name < b.name }
                return ascending ? (ifA < ifB) : (ifA > ifB)
            }
        }
        
        return workouts
    }
    
    public func selectWorkout(_ workout: StructuredWorkout) {
        guard !workoutManager.isRecording else {
            navigationManager.selectedTab = .workout
            return
        }
        workoutManager.selectedWorkout = workout
        navigationManager.selectedTab = .workout
    }
    
    public func duplicateWorkout(_ workout: StructuredWorkout) {
        let clonedSteps = workout.steps.map { step in
            WorkoutStep(
                id: UUID(),
                duration: step.duration,
                targetPowerPercent: step.targetPowerPercent,
                endTargetPowerPercent: step.endTargetPowerPercent,
                targetHeartRatePercent: step.targetHeartRatePercent,
                type: step.type,
                targetCadence: step.targetCadence
            )
        }
        let newWorkout = StructuredWorkout(
            id: UUID(),
            name: "\(workout.name) (Copy)",
            description: workout.description,
            steps: clonedSteps
        )
        repository.add(newWorkout)
    }
    
    public func deleteWorkout(_ workout: StructuredWorkout) {
        repository.delete(workout)
    }
    
    /// Imports a `.zwo`, `.mrc`, or `.erg` workout file from disk and adds it to the library.
    @discardableResult
    public func importWorkout(from url: URL) throws -> StructuredWorkout {
        let workout = try WorkoutFileCodec.parse(url: url, userFTP: settings.userFTP)
        repository.add(workout)
        return workout
    }
    
    /// Imports a `.zwo`, `.mrc`, or `.erg` workout payload from memory and adds it to the library.
    @discardableResult
    public func importWorkout(data: Data, fileName: String) throws -> StructuredWorkout {
        let workout = try WorkoutFileCodec.parse(data: data, fileName: fileName, userFTP: settings.userFTP)
        repository.add(workout)
        return workout
    }
}
