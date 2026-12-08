import Foundation

public struct FileNameGenerator {
    public static func generate(metadata: ExportMetadata, startTime: Date, extension ext: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        let dateString = formatter.string(from: startTime)
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "Z", with: "")
        
        var components: [String] = []
        
        // 1. Workout Name (Sanitize for file system)
        components.append(sanitize(metadata.workoutName))
        
        // 2. Power Meter Name
        if let pwr = metadata.powerMeterName, !pwr.isEmpty {
            components.append(sanitize(pwr))
        }
        
        // 3. HRM Name
        if let hrm = metadata.hrmName, !hrm.isEmpty {
            components.append(sanitize(hrm))
        }
        
        // 4. Optional recorder set label to prevent dual-recorder collisions
        if let setLabel = metadata.setLabel, !setLabel.isEmpty {
            components.append(sanitize(setLabel))
        }
        
        // 5. Date/Time
        components.append(dateString)
        
        let filename = components.joined(separator: "_")
        return "\(filename).\(ext)"
    }
    
    private static func sanitize(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
    }
}
