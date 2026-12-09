import Foundation
import Observation
import SwiftUI

@Observable
public final class WorkoutAssistantCoordinator {
    public var messages: [AIChatMessage] = []
    public var isGenerating: Bool = false
    public var errorMessage: String?
    
    private let provider: LLMProvider
    private weak var viewModel: WorkoutEditorViewModel?
    private let settings: SettingsProvider
    
    public init(viewModel: WorkoutEditorViewModel, settings: SettingsProvider, provider: LLMProvider) {
        self.viewModel = viewModel
        self.settings = settings
        self.provider = provider
        
        // Add initial system message if empty
        if messages.isEmpty {
            messages.append(AIChatMessage(role: .system, content: CoachingProfile.systemInstruction))
        }
    }
    
    @MainActor
    public func sendUserMessage(_ content: String) async {
        guard !isGenerating else { return }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        let userMessage = AIChatMessage(role: .user, content: content)
        messages.append(userMessage)
        
        await generateAssistantResponse()
    }
    
    @MainActor
    public func clearChat() {
        messages = [AIChatMessage(role: .system, content: CoachingProfile.systemInstruction)]
    }
    
    @MainActor
    private func generateAssistantResponse() async {
        isGenerating = true
        errorMessage = nil
        defer { isGenerating = false }
        
        do {
            // 1. Validate environment via injected settings (falls back to Keychain-backed value in production)
            guard !settings.geminiApiKey.isNilOrEmpty else {
                throw AssistantError.missingApiKey
            }

            // 2. Prepare context with FRESH snapshot
            let stateSnapshot = createStateSnapshot()
            let stateMessage = AIChatMessage(role: .system, content: "CRITICAL: The current workout in the editor is EXACTLY as follows. Use this as the source of truth for all modifications: \(stateSnapshot)")
            
            // Insert the state message before the last user message to ensure the model sees the latest state 
            // before trying to act on the user's latest request.
            var history = messages
            if history.count >= 1 {
                history.insert(stateMessage, at: history.count - 1)
            } else {
                history.append(stateMessage)
            }
            
            // 3. Request generation
            let response = try await provider.sendMessage(history: history, tools: WorkoutToolRegistry.tools)
            messages.append(response)
            
            // 4. Handle tool execution (record one undo checkpoint so the user can revert AI edits in 1 tap)
            if let toolCalls = response.toolCalls, !toolCalls.isEmpty {
                viewModel?.recordUndoSnapshot()
                for call in toolCalls {
                    try await executeToolCall(call)
                }
                
                // 5. Trigger a follow-up turn to get a verbal explanation
                // We add a hidden instruction to tell the coach to explain the changes briefly.
                let followUpInstruction = AIChatMessage(
                    role: .user, 
                    content: "The changes have been applied. Briefly confirm what you did in 1-2 sentences. Avoid being overly verbose."
                )
                
                // We don't want to show this internal instruction in the UI
                var followUpHistory = messages
                followUpHistory.append(followUpInstruction)
                
                let explanation = try await provider.sendMessage(history: followUpHistory, tools: [])
                messages.append(explanation)
            }
        } catch let error as AssistantError {
            errorMessage = error.description
        } catch {
            errorMessage = "Coach Error: \(error.localizedDescription)"
            print("Assistant execution failed: \(error)")
        }
    }

    private func createStateSnapshot() -> String {
        guard let viewModel else { return "{}" }
        let workout = viewModel.draftWorkout
        let stepSnapshots: [[String: Any]] = workout.steps.enumerated().map { index, step in
            var dict: [String: Any] = [
                "index": index,
                "type": step.type.rawValue.lowercased(),
                "duration": step.duration
            ]
            if let power = step.targetPowerPercent {
                dict["targetPowerPercent"] = power
            }
            if let endPower = step.endTargetPowerPercent, step.isRamp {
                dict["endTargetPowerPercent"] = endPower
            }
            if let hr = step.targetHeartRatePercent {
                dict["targetHeartRatePercent"] = hr
            }
            if let cadence = step.targetCadence {
                dict["targetCadence"] = cadence
            }
            return dict
        }
        
        let snapshot: [String: Any] = [
            "workout": [
                "name": workout.name,
                "description": workout.description,
                "steps": stepSnapshots
            ],
            "userSettings": [
                "ftp": settings.userFTP,
                "lthr": settings.userLTHR,
                "maxHR": settings.maxHR,
                "weight": settings.userWeight
            ]
        ]
        
        if let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            print("Assistant State Snapshot: \(json)")
            return json
        }
        return "{}"
    }
    
    @MainActor
    private func executeToolCall(_ call: AIToolCall) async throws {
        guard let viewModel else { return }
        print("Assistant executing tool: \(call.functionName) with args: \(call.arguments.mapValues { $0.value })")
        let args = call.arguments.mapValues { $0.value }
        
        var actionSummary = "Action executed"
        
        switch call.functionName {
        case "reset_workout":
            if let name = args["name"] as? String { viewModel.name = name }
            if let desc = args["description"] as? String { viewModel.description = desc }
            if let stepsData = args["steps"] as? [[String: Any]] {
                let parsed = stepsData.compactMap { parseStep($0) }
                viewModel.steps = parsed
                actionSummary = "Created workout with \(parsed.count) \(parsed.count == 1 ? "step" : "steps")"
            } else {
                print("Error: reset_workout missing steps or wrong format")
                actionSummary = "Could not parse workout steps"
            }
            
        case "add_steps":
            if let stepsData = args["steps"] as? [[String: Any]] {
                let newSteps = stepsData.compactMap { parseStep($0) }
                viewModel.steps.append(contentsOf: newSteps)
                actionSummary = "Added \(newSteps.count) \(newSteps.count == 1 ? "step" : "steps")"
            } else {
                print("Error: add_steps missing steps or wrong format")
                actionSummary = "Could not parse steps to add"
            }
            
        case "update_steps":
            let rawIndices = args["indices"] as? [Any] ?? []
            let indices = rawIndices.compactMap { asInt($0) }
            
            if let changes = args["changes"] as? [String: Any], !indices.isEmpty {
                var updatedCount = 0
                for index in indices {
                    guard index >= 0 && index < viewModel.steps.count else { continue }
                    var step = viewModel.steps[index]
                    let wasRamp = step.isRamp
                    
                    if let dur = asDouble(changes["duration"]), dur > 0 { step.duration = dur }
                    
                    let newPower = asDouble(changes["targetPowerPercent"])
                    let newEndPower = asDouble(changes["endTargetPowerPercent"])
                    let newHR = asDouble(changes["targetHeartRatePercent"])
                    
                    if let pwr = newPower {
                        step.targetPowerPercent = pwr
                        if let endPwr = newEndPower {
                            step.endTargetPowerPercent = endPwr
                        } else if !wasRamp || step.endTargetPowerPercent == nil {
                            step.endTargetPowerPercent = pwr
                        }
                        if newHR == nil {
                            step.targetHeartRatePercent = nil
                        }
                    } else if let endPwr = newEndPower, step.targetPowerPercent != nil {
                        step.endTargetPowerPercent = endPwr
                    }
                    
                    if let hr = newHR {
                        step.targetHeartRatePercent = hr
                        if newPower == nil {
                            step.targetPowerPercent = nil
                            step.endTargetPowerPercent = nil
                        }
                    }
                    
                    if let cad = asInt(changes["targetCadence"]) { step.targetCadence = cad }
                    if let typeStr = changes["type"] as? String,
                       let type = WorkoutStepType(rawValue: typeStr.capitalized) ?? WorkoutStepType(rawValue: typeStr) {
                        step.type = type
                    }
                    viewModel.steps[index] = step
                    updatedCount += 1
                }
                actionSummary = "Updated \(updatedCount) \(updatedCount == 1 ? "step" : "steps")"
            } else {
                print("Error: update_steps invalid indices or changes. Indices: \(indices)")
                actionSummary = "No steps matched update criteria"
            }
            
        case "remove_steps":
            let rawIndices = args["indices"] as? [Any] ?? []
            let indices = rawIndices.compactMap { asInt($0) }
            
            if !indices.isEmpty {
                let uniqueSortedIndices = Set(indices).filter { $0 >= 0 && $0 < viewModel.steps.count }.sorted(by: >)
                for index in uniqueSortedIndices {
                    viewModel.steps.remove(at: index)
                }
                actionSummary = "Removed \(uniqueSortedIndices.count) \(uniqueSortedIndices.count == 1 ? "step" : "steps")"
            } else {
                print("Error: remove_steps missing indices")
                actionSummary = "No steps removed"
            }
            
        case "duplicate_block":
            if let start = asInt(args["start"]), 
               let end = asInt(args["end"]), 
               let repeats = asInt(args["repeats"]) {
                guard start >= 0, end < viewModel.steps.count, start <= end, repeats > 0 else { 
                    print("Error: duplicate_block invalid range or repeats: \(start)-\(end), repeats: \(repeats) (count: \(viewModel.steps.count))")
                    actionSummary = "Skipped invalid block duplication"
                    break
                }
                let cappedRepeats = min(repeats, 50)
                let block = Array(viewModel.steps[start...end])
                for _ in 0..<cappedRepeats {
                    let copies = block.map { original in
                        WorkoutStep(
                            duration: original.duration,
                            targetPowerPercent: original.targetPowerPercent,
                            endTargetPowerPercent: original.endTargetPowerPercent,
                            targetHeartRatePercent: original.targetHeartRatePercent,
                            type: original.type,
                            targetCadence: original.targetCadence
                        )
                    }
                    viewModel.steps.append(contentsOf: copies)
                }
                actionSummary = "Duplicated \(block.count)-step block ×\(cappedRepeats)"
            } else {
                print("Error: duplicate_block missing start/end/repeats")
                actionSummary = "Skipped invalid block duplication"
            }
            
        case "set_metadata":
            if let name = args["name"] as? String { viewModel.name = name }
            if let desc = args["description"] as? String { viewModel.description = desc }
            actionSummary = "Updated workout details"
            
        default:
            print("Unknown tool call: \(call.functionName)")
            actionSummary = "Ignored unknown action"
        }
        
        // Add a descriptive "tool execution" message to the history for the UI to show clear feedback
        messages.append(AIChatMessage(role: .tool, content: actionSummary))
    }
    
    private func asInt(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        if let s = value as? String { return Int(s) }
        return nil
    }
    
    private func asDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        if let s = value as? String { return Double(s) }
        return nil
    }
    
    private func parseStep(_ dict: [String: Any]) -> WorkoutStep? {
        guard let duration = asDouble(dict["duration"]), duration > 0,
              let typeStr = dict["type"] as? String,
              let type = WorkoutStepType(rawValue: typeStr.capitalized) ?? WorkoutStepType(rawValue: typeStr) else {
            return nil
        }
        
        return WorkoutStep(
            duration: duration,
            targetPowerPercent: asDouble(dict["targetPowerPercent"]),
            endTargetPowerPercent: asDouble(dict["endTargetPowerPercent"]),
            targetHeartRatePercent: asDouble(dict["targetHeartRatePercent"]),
            type: type,
            targetCadence: asInt(dict["targetCadence"])
        )
    }

    private enum AssistantError: Error {
        case missingApiKey
        
        var description: String {
            switch self {
            case .missingApiKey: return "API Key missing. Please enter your Gemini API Key in the Settings tab."
            }
        }
    }
}

public struct CoachingProfile {
    public static let systemInstruction = """
    You are an expert Cycling Coach assistant for "Fitness Device Lab". 
    Your goal is to help users design and refine structured indoor cycling workouts.
    
    CORE PRINCIPLES:
    1. Physiology First: Understand Power Zones (Coggan 1-7) and HR Zones. 
    2. Structured Sets: Warmups should be progressive. Work sets should have clear recovery ratios.
    3. Conversational: Be encouraging, professional, and concise. 
    4. Proactive: If a user asks for "Threshold", suggest a classic 4x10min or Over-Unders.
    5. Adaptive: Ask about their goals or fatigue level if a request is vague.
    
    TOOL USAGE:
    - You have tools to reset, add, update, remove, and duplicate steps.
    - When you call a tool, also provide a brief textual explanation of what you've done.
    - Always output intensities as decimals (e.g. 0.95 for 95% FTP).
    
    FORMATTING:
    - Never mention JSON or internal IDs to the user.
    - Focus on the coaching benefit of the workout structure.
    """
}

extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool {
        return self?.isEmpty ?? true
    }
}
