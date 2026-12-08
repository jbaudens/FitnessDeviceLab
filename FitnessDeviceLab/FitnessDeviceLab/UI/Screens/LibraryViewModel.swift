import Foundation
import Observation
import SwiftUI

@Observable
public class LibraryViewModel {
    private let repository: WorkoutRepository
    private let workoutManager: WorkoutSessionManager
    private let navigationManager: NavigationManager
    public let settings: SettingsManager
    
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
    
    public init(repository: WorkoutRepository, workoutManager: WorkoutSessionManager, settings: SettingsManager, navigationManager: NavigationManager) {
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
            let result: Bool
            switch order {
            case .name:
                result = a.name < b.name
            case .duration:
                result = a.totalDuration < b.totalDuration
            case .intensity:
                result = a.intensityFactor < b.intensityFactor
            }
            return ascending ? result : !result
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
        let newWorkout = StructuredWorkout(
            id: UUID(),
            name: "\(workout.name) (Copy)",
            description: workout.description,
            steps: workout.steps
        )
        repository.add(newWorkout)
    }
    
    public func deleteWorkout(_ workout: StructuredWorkout) {
        repository.delete(workout)
    }
}
