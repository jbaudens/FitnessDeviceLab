import Foundation

/// Supported activity file formats produced by session export.
public nonisolated enum SessionExportFormat: String, CaseIterable, Identifiable, Hashable, Sendable {
    case fit
    case tcx
    case other
    
    public var id: String { rawValue }
    
    /// Uppercase extension badge for UI menus and pickers.
    public var badge: String {
        switch self {
        case .fit: return ".FIT"
        case .tcx: return ".TCX"
        case .other: return "FILE"
        }
    }
    
    /// SF Symbol representing the export file format.
    public var systemImage: String {
        switch self {
        case .fit: return "bolt.horizontal.circle"
        case .tcx: return "doc.text"
        case .other: return "doc"
        }
    }
    
    /// Sort priority placing `.fit` ahead of `.tcx` and any other files.
    public var sortPriority: Int {
        switch self {
        case .fit: return 0
        case .tcx: return 1
        case .other: return 2
        }
    }
    
    /// Whether Garmin Connect's official web importer natively accepts this format.
    public var isGarminSupported: Bool {
        switch self {
        case .fit, .tcx: return true
        case .other: return false
        }
    }
}

/// Identifies which dual-sensor recorder produced an exported file, when applicable.
public nonisolated enum RecorderSetTag: String, CaseIterable, Hashable, Sendable {
    case setA = "Set A"
    case setB = "Set B"
    
    public var sortPriority: Int {
        switch self {
        case .setA: return 0
        case .setB: return 1
        }
    }
}

/// Classified descriptor for a single exported activity file URL (`.fit`, `.tcx`, etc.).
public nonisolated struct SessionExportFile: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let format: SessionExportFormat
    public let setTag: RecorderSetTag?
    
    /// Official Garmin Connect web activity import page.
    public static let garminImportURL: URL = {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "connect.garmin.com"
        components.path = "/modern/import-data"
        return components.url ?? URL(fileURLWithPath: "/")
    }()
    
    public init(url: URL) {
        self.url = url.standardizedFileURL
        self.format = Self.classifyFormat(for: url)
        self.setTag = Self.detectSetTag(for: url)
    }
    
    public var fileName: String {
        url.lastPathComponent
    }
    
    /// Concise display label such as `.FIT`, `Set A .FIT`, or `Set B .TCX`.
    public var shortLabel: String {
        let formatLabel = format == .other && !url.pathExtension.isEmpty
            ? ".\(url.pathExtension.uppercased())"
            : format.badge
        guard let setTag else { return formatLabel }
        return "\(setTag.rawValue) \(formatLabel)"
    }
    
    /// Builds a deduplicated, canonically sorted catalog from exported URLs (`.FIT` before `.TCX`, `Set A` before `Set B`).
    public static func catalog(from urls: [URL]) -> [SessionExportFile] {
        var seen: Set<URL> = []
        var items: [SessionExportFile] = []
        for url in urls {
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized).inserted else { continue }
            items.append(SessionExportFile(url: standardized))
        }
        
        return items.sorted { lhs, rhs in
            if lhs.format.sortPriority != rhs.format.sortPriority {
                return lhs.format.sortPriority < rhs.format.sortPriority
            }
            let lhsSet = lhs.setTag?.sortPriority ?? 2
            let rhsSet = rhs.setTag?.sortPriority ?? 2
            if lhsSet != rhsSet {
                return lhsSet < rhsSet
            }
            return lhs.fileName.localizedCaseInsensitiveCompare(rhs.fileName) == .orderedAscending
        }
    }
    
    /// Returns the preferred file to highlight for Garmin Connect upload (`.FIT` first, preferring `Set A`, then `.TCX`).
    public static func preferredGarminFile(from catalog: [SessionExportFile]) -> SessionExportFile? {
        catalog.first(where: { $0.format == .fit })
            ?? catalog.first(where: { $0.format == .tcx })
    }
    
    private static func classifyFormat(for url: URL) -> SessionExportFormat {
        switch url.pathExtension.lowercased() {
        case "fit": return .fit
        case "tcx": return .tcx
        default: return .other
        }
    }
    
    private static func detectSetTag(for url: URL) -> RecorderSetTag? {
        let stem = url.deletingPathExtension().lastPathComponent
        let tokens = stem.split { ch in
            ch == "_" || ch == "-" || ch.isWhitespace
        }.map { $0.lowercased() }
        
        if tokens.contains("seta") { return .setA }
        if tokens.contains("setb") { return .setB }
        return nil
    }
}
