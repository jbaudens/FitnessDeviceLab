import Foundation
import Observation
import SwiftUI
import GoogleGenerativeAI

@Observable
public class WorkoutEditorViewModel {
    public var name: String
    public var description: String
    public var steps: [WorkoutStep]
    public var selectedStepID: UUID?
    public var selectedStepIDs: Set<UUID> = []
    public let id: UUID
    
    public var assistant: WorkoutAssistantCoordinator?
    
    private let repository: WorkoutRepository
    public let isNewWorkout: Bool
    
    private struct EditorSnapshot: Equatable {
        let name: String
        let description: String
        let steps: [WorkoutStep]
    }
    
    private var initialSnapshot: EditorSnapshot
    private var undoStack: [EditorSnapshot] = []
    private var redoStack: [EditorSnapshot] = []
    private let maxUndoHistory = 40
    
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    
    public var hasUnsavedChanges: Bool {
        currentSnapshot != initialSnapshot
    }
    
    private var currentSnapshot: EditorSnapshot {
        EditorSnapshot(name: name, description: description, steps: steps)
    }
    
    public init(workout: StructuredWorkout? = nil, repository: WorkoutRepository = .shared) {
        self.repository = repository
        let initialName: String
        let initialDescription: String
        let initialSteps: [WorkoutStep]
        if let workout = workout {
            self.id = workout.id
            initialName = workout.name
            initialDescription = workout.description
            initialSteps = workout.steps
            self.isNewWorkout = false
        } else {
            self.id = UUID()
            initialName = "New Workout"
            initialDescription = ""
            initialSteps = []
            self.isNewWorkout = true
        }
        self.name = initialName
        self.description = initialDescription
        self.steps = initialSteps
        self.initialSnapshot = EditorSnapshot(name: initialName, description: initialDescription, steps: initialSteps)
        self.selectedStepID = nil
    }
    
    /// Records the current draft state onto the undo stack prior to a mutation.
    public func recordUndoSnapshot() {
        let snapshot = currentSnapshot
        if undoStack.last == snapshot { return }
        undoStack.append(snapshot)
        if undoStack.count > maxUndoHistory {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }
    
    /// Restores the most recent state from the undo stack.
    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(currentSnapshot)
        applySnapshot(previous)
    }
    
    /// Reapplies the most recently undone state.
    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(currentSnapshot)
        applySnapshot(next)
    }
    
    private func applySnapshot(_ snapshot: EditorSnapshot) {
        name = snapshot.name
        description = snapshot.description
        steps = snapshot.steps
        let validIDs = Set(steps.map(\.id))
        selectedStepIDs = selectedStepIDs.intersection(validIDs)
        if let currentID = selectedStepID, !validIDs.contains(currentID) {
            selectedStepID = selectedStepIDs.first
        }
    }
    
    public func enableAssistant(settings: SettingsProvider, apiKey: String) {
        let adapter = GeminiAdapter(apiKey: apiKey)
        self.assistant = WorkoutAssistantCoordinator(viewModel: self, settings: settings, provider: adapter)
    }
    
    public var draftWorkout: StructuredWorkout {
        StructuredWorkout(id: id, name: name, description: description, steps: steps)
    }
    
    public var totalDuration: TimeInterval {
        draftWorkout.totalDuration
    }
    
    public var intensityFactor: Double {
        draftWorkout.intensityFactor
    }
    
    public var tss: Double {
        draftWorkout.tss
    }
    
    public var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && 
        !steps.isEmpty && 
        totalDuration > 0
    }
    
    public func save() {
        guard canSave else { return }
        
        let workout = draftWorkout
        if isNewWorkout {
            repository.add(workout)
        } else {
            repository.update(workout)
        }
        initialSnapshot = currentSnapshot
    }
    
    public func deleteWorkout() {
        guard !isNewWorkout else { return }
        repository.delete(draftWorkout)
    }
    
    public func addStep(_ step: WorkoutStep) {
        recordUndoSnapshot()
        steps.append(step)
        selectedStepID = step.id
        selectedStepIDs = [step.id]
    }
    
    public func duplicateStep(id: UUID) {
        duplicateSteps(ids: [id])
    }
    
    public func duplicateSteps(ids: Set<UUID>) {
        let sortedIndices = ids.compactMap { id in steps.firstIndex(where: { $0.id == id }) }.sorted()
        guard let lastIndex = sortedIndices.last else { return }
        recordUndoSnapshot()
        
        let originalSteps = sortedIndices.map { steps[$0] }
        let copies = originalSteps.map { original in
            WorkoutStep(
                duration: original.duration,
                targetPowerPercent: original.targetPowerPercent,
                endTargetPowerPercent: original.endTargetPowerPercent,
                targetHeartRatePercent: original.targetHeartRatePercent,
                type: original.type,
                targetCadence: original.targetCadence
            )
        }
        
        let insertAt = lastIndex + 1
        steps.insert(contentsOf: copies, at: insertAt)
        
        selectedStepIDs = Set(copies.map { $0.id })
        selectedStepID = copies.first?.id
    }
    
    public func deleteStep(id: UUID) {
        deleteSteps(ids: [id])
    }
    
    public func deleteSteps(ids: Set<UUID>) {
        guard steps.contains(where: { ids.contains($0.id) }) else { return }
        recordUndoSnapshot()
        steps.removeAll(where: { ids.contains($0.id) })
        if ids.contains(selectedStepID ?? UUID()) {
            selectedStepID = nil
        }
        selectedStepIDs.subtract(ids)
    }
    
    public func moveStepsLeft(ids: Set<UUID>) {
        let sortedIndices = ids.compactMap { id in steps.firstIndex(where: { $0.id == id }) }.sorted()
        guard let first = sortedIndices.first, first > 0 else { return }
        recordUndoSnapshot()
        
        withAnimation {
            for index in sortedIndices {
                steps.swapAt(index, index - 1)
            }
        }
    }
    
    public func moveStepsRight(ids: Set<UUID>) {
        let sortedIndices = ids.compactMap { id in steps.firstIndex(where: { $0.id == id }) }.sorted(by: >)
        guard let last = sortedIndices.first, last < steps.count - 1 else { return }
        recordUndoSnapshot()
        
        withAnimation {
            for index in sortedIndices {
                steps.swapAt(index, index + 1)
            }
        }
    }
}
