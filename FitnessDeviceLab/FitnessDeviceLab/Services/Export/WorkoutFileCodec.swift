import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Supported structured workout file formats for import and export.
public nonisolated enum WorkoutFileFormat: String, CaseIterable, Identifiable, Sendable {
    case zwo
    case mrc
    case erg
    
    public var id: String { rawValue }
    
    public var displayName: String {
        switch self {
        case .zwo: return "Zwift (.zwo)"
        case .mrc: return "MRC (% FTP)"
        case .erg: return "ERG (Watts)"
        }
    }
    
    public var fileExtension: String { rawValue }
}

/// Errors thrown while decoding or encoding structured workout files.
public nonisolated enum WorkoutFileCodecError: LocalizedError, Sendable, Equatable {
    case unsupportedFormat(String)
    case unreadableData
    case invalidXML(String)
    case invalidCourseData(String)
    case emptyWorkout
    
    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            let label = ext.isEmpty ? "unknown" : ".\(ext)"
            return "Unsupported workout format (\(label)). Supported formats are .zwo, .mrc, and .erg."
        case .unreadableData:
            return "Could not read the workout file as UTF-8 text."
        case .invalidXML(let detail):
            return "Invalid Zwift (.zwo) XML: \(detail)"
        case .invalidCourseData(let detail):
            return "Invalid MRC/ERG course data: \(detail)"
        case .emptyWorkout:
            return "The workout file does not contain any valid steps."
        }
    }
}

/// Parses and serializes structured cycling workouts in `.zwo` (Zwift XML), `.mrc` (% FTP), and `.erg` (absolute watts) formats.
public enum WorkoutFileCodec {
    
    /// Content types accepted by SwiftUI `.fileImporter` so `.zwo`, `.mrc`, and `.erg` files are selectable even without third-party apps installed.
    public static var supportedImportContentTypes: [UTType] {
        var types: [UTType] = [.xml, .plainText, .data]
        for ext in ["zwo", "mrc", "erg"] {
            if let custom = UTType(filenameExtension: ext) {
                types.append(custom)
            }
        }
        return types
    }
    
    // MARK: - Import
    
    /// Reads a workout file from disk (handling security-scoped URLs) and decodes it into a `StructuredWorkout`.
    public static func parse(url: URL, userFTP: Double = 250.0) throws -> StructuredWorkout {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let data = try Data(contentsOf: url)
        return try parse(data: data, fileName: url.lastPathComponent, userFTP: userFTP)
    }
    
    /// Decodes a `.zwo`, `.mrc`, or `.erg` payload into a `StructuredWorkout`.
    public static func parse(data: Data, fileName: String, userFTP: Double = 250.0) throws -> StructuredWorkout {
        let baseName = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let fallbackName = baseName.isEmpty ? "Imported Workout" : baseName
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        
        if let format = detectFormat(extension: ext, data: data) {
            switch format {
            case .zwo:
                return try parseZWO(data: data, fallbackName: fallbackName)
            case .mrc:
                return try parseCourseFile(data: data, isAbsoluteWatts: false, fallbackName: fallbackName, userFTP: userFTP)
            case .erg:
                return try parseCourseFile(data: data, isAbsoluteWatts: true, fallbackName: fallbackName, userFTP: userFTP)
            }
        }
        
        throw WorkoutFileCodecError.unsupportedFormat(ext)
    }
    
    private static func detectFormat(extension ext: String, data: Data) -> WorkoutFileFormat? {
        switch ext {
        case "zwo": return .zwo
        case "mrc": return .mrc
        case "erg": return .erg
        default: break
        }
        
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let upper = text.uppercased()
        if upper.contains("<WORKOUT_FILE") || upper.contains("<WORKOUT>") {
            return .zwo
        }
        if upper.contains("[COURSE DATA]") {
            return upper.contains("MINUTES WATTS") ? .erg : .mrc
        }
        return nil
    }
    
    // MARK: - Export
    
    /// Serializes a `StructuredWorkout` into Zwift `.zwo` XML data.
    public nonisolated static func exportZWO(_ workout: StructuredWorkout) -> Data {
        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append("<workout_file>")
        lines.append("    <author>Fitness Device Lab</author>")
        lines.append("    <name>\(xmlEscape(workout.name))</name>")
        lines.append("    <description>\(xmlEscape(workout.description))</description>")
        lines.append("    <sportType>bike</sportType>")
        lines.append("    <workout>")
        
        for step in workout.steps {
            let duration = max(1, Int(round(step.duration)))
            let cadenceAttr = step.targetCadence.map { #" Cadence="\#($0)""# } ?? ""
            
            guard let start = step.targetPowerPercent else {
                lines.append(#"        <FreeRide Duration="\#(duration)"\#(cadenceAttr)/>"#)
                continue
            }
            
            let end = step.endTargetPowerPercent ?? start
            let startStr = formatDecimal(start, places: 4)
            let endStr = formatDecimal(end, places: 4)
            
            switch step.type {
            case .warmup:
                lines.append(#"        <Warmup Duration="\#(duration)" PowerLow="\#(startStr)" PowerHigh="\#(endStr)"\#(cadenceAttr)/>"#)
            case .cooldown:
                lines.append(#"        <Cooldown Duration="\#(duration)" PowerLow="\#(startStr)" PowerHigh="\#(endStr)"\#(cadenceAttr)/>"#)
            case .work, .recovery:
                if abs(end - start) > 0.001 {
                    lines.append(#"        <Ramp Duration="\#(duration)" PowerLow="\#(startStr)" PowerHigh="\#(endStr)"\#(cadenceAttr)/>"#)
                } else {
                    lines.append(#"        <SteadyState Duration="\#(duration)" Power="\#(startStr)"\#(cadenceAttr)/>"#)
                }
            }
        }
        
        lines.append("    </workout>")
        lines.append("</workout_file>")
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
    
    /// Serializes a `StructuredWorkout` into `.mrc` (% of FTP) course data.
    public nonisolated static func exportMRC(_ workout: StructuredWorkout) -> Data {
        let sanitizedFileName = sanitizedFilename(for: workout.name, extension: "mrc")
        let cleanDescription = workout.description
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        var lines: [String] = [
            "[COURSE HEADER]",
            "VERSION = 2",
            "UNITS = ENGLISH",
            "DESCRIPTION = \(cleanDescription)",
            "FILE NAME = \(sanitizedFileName)",
            "MINUTES PERCENT",
            "[END COURSE HEADER]",
            "[COURSE DATA]"
        ]
        
        var elapsedMinutes: Double = 0.0
        for step in workout.steps where step.duration > 0 {
            let startPct = (step.targetPowerPercent ?? 0.5) * 100.0
            let endPct = (step.endTargetPowerPercent ?? step.targetPowerPercent ?? 0.5) * 100.0
            let nextMinutes = elapsedMinutes + (step.duration / 60.0)
            
            lines.append("\(formatDecimal(elapsedMinutes, places: 2))\t\(formatDecimal(startPct, places: 1))")
            lines.append("\(formatDecimal(nextMinutes, places: 2))\t\(formatDecimal(endPct, places: 1))")
            elapsedMinutes = nextMinutes
        }
        
        lines.append("[END COURSE DATA]")
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
    
    /// Generates a safe filename for exporting a workout in the requested format.
    public nonisolated static func sanitizedFilename(for workoutName: String, extension ext: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let filtered = workoutName.unicodeScalars
            .filter { allowed.contains($0) }
            .map { Character($0) }
        let collapsed = String(filtered)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        let stem = collapsed.isEmpty ? "Workout" : collapsed
        return "\(stem).\(ext)"
    }
    
    // MARK: - ZWO Parser
    
    private static func parseZWO(data: Data, fallbackName: String) throws -> StructuredWorkout {
        let delegate = ZWOXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        
        guard parser.parse() else {
            let message = parser.parserError?.localizedDescription ?? "Malformed XML document."
            throw WorkoutFileCodecError.invalidXML(message)
        }
        
        guard !delegate.parsedSteps.isEmpty else {
            throw WorkoutFileCodecError.emptyWorkout
        }
        
        let steps = delegate.parsedSteps.map { raw in
            WorkoutStep(
                duration: raw.duration,
                targetPowerPercent: raw.startPower,
                endTargetPowerPercent: raw.endPower,
                type: raw.type,
                targetCadence: raw.cadence
            )
        }
        
        let trimmedName = delegate.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDesc = delegate.workoutDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        
        return StructuredWorkout(
            name: trimmedName.isEmpty ? fallbackName : trimmedName,
            description: trimmedDesc.isEmpty ? "Imported from Zwift (.zwo)" : trimmedDesc,
            steps: steps
        )
    }
    
    // MARK: - MRC / ERG Parser
    
    private static func parseCourseFile(
        data: Data,
        isAbsoluteWatts: Bool,
        fallbackName: String,
        userFTP: Double
    ) throws -> StructuredWorkout {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw WorkoutFileCodecError.unreadableData
        }
        
        let lines = text.components(separatedBy: .newlines)
        var inHeader = false
        var inCourseData = false
        var sawCourseData = false
        var headerDescription: String?
        var headerFileName: String?
        var headerFTP: Double?
        var headerIndicatesWatts = isAbsoluteWatts
        var points: [(minutes: Double, value: Double)] = []
        
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            
            let upper = trimmed.uppercased()
            if upper == "[COURSE HEADER]" {
                inHeader = true
                inCourseData = false
                continue
            } else if upper == "[END COURSE HEADER]" {
                inHeader = false
                continue
            } else if upper == "[COURSE DATA]" {
                inHeader = false
                inCourseData = true
                sawCourseData = true
                continue
            } else if upper == "[END COURSE DATA]" {
                inCourseData = false
                continue
            }
            
            if inHeader {
                if upper.contains("MINUTES") && upper.contains("WATTS") {
                    headerIndicatesWatts = true
                } else if upper.contains("MINUTES") && upper.contains("PERCENT") {
                    headerIndicatesWatts = false
                } else if let eqIndex = trimmed.firstIndex(of: "=") {
                    let key = trimmed[..<eqIndex].trimmingCharacters(in: .whitespaces).uppercased()
                    let value = trimmed[trimmed.index(after: eqIndex)...].trimmingCharacters(in: .whitespaces)
                    switch key {
                    case "DESCRIPTION":
                        if !value.isEmpty { headerDescription = value }
                    case "FILE NAME":
                        if !value.isEmpty { headerFileName = value }
                    case "FTP":
                        if let ftp = Double(value), ftp > 0 { headerFTP = ftp }
                    default:
                        break
                    }
                }
            } else if inCourseData {
                let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
                guard parts.count >= 2,
                      let minutes = Double(parts[0]),
                      let value = Double(parts[1]),
                      minutes.isFinite, value.isFinite else {
                    throw WorkoutFileCodecError.invalidCourseData("Malformed data line: '\(trimmed)'")
                }
                points.append((minutes: minutes, value: value))
            }
        }
        
        guard sawCourseData, points.count >= 2 else {
            throw WorkoutFileCodecError.invalidCourseData("Expected a [COURSE DATA] section with at least two points.")
        }
        
        let referenceFTP = (headerFTP ?? userFTP) > 0 ? (headerFTP ?? userFTP) : 250.0
        var rawSegments: [(duration: TimeInterval, startPct: Double, endPct: Double)] = []
        
        for idx in 0..<(points.count - 1) {
            let p0 = points[idx]
            let p1 = points[idx + 1]
            let deltaMinutes = p1.minutes - p0.minutes
            guard deltaMinutes > 0.0001 else { continue }
            
            let durationSeconds = round(deltaMinutes * 60.0)
            guard durationSeconds > 0 else { continue }
            
            let startPct: Double
            let endPct: Double
            if headerIndicatesWatts {
                startPct = max(0.0, p0.value / referenceFTP)
                endPct = max(0.0, p1.value / referenceFTP)
            } else {
                startPct = max(0.0, p0.value / 100.0)
                endPct = max(0.0, p1.value / 100.0)
            }
            rawSegments.append((duration: durationSeconds, startPct: startPct, endPct: endPct))
        }
        
        guard !rawSegments.isEmpty else {
            throw WorkoutFileCodecError.emptyWorkout
        }
        
        let steps: [WorkoutStep] = rawSegments.enumerated().map { index, segment in
            let stepType: WorkoutStepType
            if index == 0 && segment.endPct > segment.startPct + 0.01 {
                stepType = .warmup
            } else if index == rawSegments.count - 1 && segment.endPct < segment.startPct - 0.01 {
                stepType = .cooldown
            } else if abs(segment.endPct - segment.startPct) <= 0.001 && segment.startPct <= 0.55 {
                stepType = .recovery
            } else {
                stepType = .work
            }
            
            return WorkoutStep(
                duration: segment.duration,
                targetPowerPercent: segment.startPct,
                endTargetPowerPercent: segment.endPct,
                type: stepType
            )
        }
        
        let resolvedName: String = {
            if let fileName = headerFileName {
                let stem = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
                if !stem.isEmpty { return stem }
            }
            return fallbackName
        }()
        
        let formatLabel = headerIndicatesWatts ? ".erg" : ".mrc"
        let resolvedDescription = headerDescription ?? "Imported from \(formatLabel)"
        
        return StructuredWorkout(
            name: resolvedName,
            description: resolvedDescription,
            steps: steps
        )
    }
    
    // MARK: - Formatting Helpers
    
    private nonisolated static func xmlEscape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
    
    private nonisolated static func formatDecimal(_ value: Double, places: Int) -> String {
        String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

// MARK: - ZWO XML Delegate

private nonisolated struct ZWOParsedStep: Sendable {
    let duration: TimeInterval
    let startPower: Double?
    let endPower: Double?
    let type: WorkoutStepType
    let cadence: Int?
}

private nonisolated final class ZWOXMLParserDelegate: NSObject, XMLParserDelegate {
    var name: String = ""
    var workoutDescription: String = ""
    var parsedSteps: [ZWOParsedStep] = []
    
    private var currentElement: String = ""
    private var inWorkoutSection: Bool = false
    private var characterBuffer: String = ""
    
    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lowerName = elementName.lowercased()
        currentElement = lowerName
        characterBuffer = ""
        
        if lowerName == "workout" {
            inWorkoutSection = true
            return
        }
        
        guard inWorkoutSection else { return }
        
        // Normalize attribute keys to lowercase for compatibility with third-party .zwo generators
        var attrs: [String: String] = [:]
        for (k, v) in attributeDict {
            attrs[k.lowercased()] = v
        }
        
        switch lowerName {
        case "warmup":
            appendRampOrSteady(attrs: attrs, type: .warmup)
        case "cooldown":
            appendRampOrSteady(attrs: attrs, type: .cooldown)
        case "ramp":
            appendRampOrSteady(attrs: attrs, type: .work)
        case "steadystate":
            guard let duration = doubleAttr("duration", in: attrs), duration > 0 else { return }
            let power = doubleAttr("power", in: attrs)
                ?? doubleAttr("powerlow", in: attrs)
                ?? doubleAttr("powerhigh", in: attrs)
            let cadence = intAttr("cadence", in: attrs)
            parsedSteps.append(ZWOParsedStep(
                duration: duration,
                startPower: power,
                endPower: power,
                type: .work,
                cadence: cadence
            ))
        case "freeride":
            guard let duration = doubleAttr("duration", in: attrs), duration > 0 else { return }
            let cadence = intAttr("cadence", in: attrs)
            parsedSteps.append(ZWOParsedStep(
                duration: duration,
                startPower: nil,
                endPower: nil,
                type: .work,
                cadence: cadence
            ))
        case "intervalst":
            let repeatCount = max(1, intAttr("repeat", in: attrs) ?? 1)
            let onDuration = doubleAttr("onduration", in: attrs) ?? 0
            let offDuration = doubleAttr("offduration", in: attrs) ?? 0
            let onPower = doubleAttr("onpower", in: attrs)
            let offPower = doubleAttr("offpower", in: attrs)
            let onCadence = intAttr("cadence", in: attrs)
            let offCadence = intAttr("cadenceresting", in: attrs)
            
            for _ in 0..<repeatCount {
                if onDuration > 0 {
                    parsedSteps.append(ZWOParsedStep(
                        duration: onDuration,
                        startPower: onPower,
                        endPower: onPower,
                        type: .work,
                        cadence: onCadence
                    ))
                }
                if offDuration > 0 {
                    parsedSteps.append(ZWOParsedStep(
                        duration: offDuration,
                        startPower: offPower,
                        endPower: offPower,
                        type: .recovery,
                        cadence: offCadence
                    ))
                }
            }
        default:
            break
        }
    }
    
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if !inWorkoutSection && (currentElement == "name" || currentElement == "description") {
            characterBuffer.append(string)
        }
    }
    
    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lowerName = elementName.lowercased()
        if lowerName == "workout" {
            inWorkoutSection = false
        } else if !inWorkoutSection {
            if lowerName == "name" {
                name = characterBuffer
            } else if lowerName == "description" {
                workoutDescription = characterBuffer
            }
        }
        currentElement = ""
        characterBuffer = ""
    }
    
    private func appendRampOrSteady(attrs: [String: String], type: WorkoutStepType) {
        guard let duration = doubleAttr("duration", in: attrs), duration > 0 else { return }
        let startPower = doubleAttr("powerlow", in: attrs) ?? doubleAttr("power", in: attrs)
        let endPower = doubleAttr("powerhigh", in: attrs) ?? startPower
        let cadence = intAttr("cadence", in: attrs)
        parsedSteps.append(ZWOParsedStep(
            duration: duration,
            startPower: startPower,
            endPower: endPower,
            type: type,
            cadence: cadence
        ))
    }
    
    private func doubleAttr(_ key: String, in attrs: [String: String]) -> Double? {
        guard let raw = attrs[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              let val = Double(raw),
              val.isFinite else { return nil }
        return val
    }
    
    private func intAttr(_ key: String, in attrs: [String: String]) -> Int? {
        guard let val = doubleAttr(key, in: attrs) else { return nil }
        let rounded = Int(round(val))
        return rounded > 0 ? rounded : nil
    }
}

// MARK: - SwiftUI ShareLink Transferable Wrapper

/// Lazy file-backed transferable representation for sharing `.zwo` and `.mrc` workout files via `ShareLink`.
public nonisolated struct ExportedWorkoutDocument: Transferable, Sendable {
    public let workout: StructuredWorkout
    public let format: WorkoutFileFormat
    
    public init(workout: StructuredWorkout, format: WorkoutFileFormat) {
        self.workout = workout
        self.format = format
    }
    
    public var suggestedFilename: String {
        WorkoutFileCodec.sanitizedFilename(for: workout.name, extension: format.fileExtension)
    }
    
    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { document in
            let data: Data
            switch document.format {
            case .zwo:
                data = WorkoutFileCodec.exportZWO(document.workout)
            case .mrc, .erg:
                data = WorkoutFileCodec.exportMRC(document.workout)
            }
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FitnessDeviceLabWorkoutExports", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(document.suggestedFilename)
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
