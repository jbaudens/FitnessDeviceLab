import Foundation
import CoreBluetooth
import Observation
import OSLog

/// Logical category for CoreBluetooth diagnostic traffic events.
nonisolated public enum BLELogCategory: String, CaseIterable, Identifiable, Sendable {
    case central = "CENTRAL"
    case discovery = "DISC"
    case connection = "CONN"
    case rx = "RX"
    case tx = "TX"
    case error = "ERR"
    
    public var id: String { rawValue }
}

/// A single structured, timestamped CoreBluetooth diagnostic event.
nonisolated public struct BLELogEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let category: BLELogCategory
    public let device: String
    public let deviceID: String?
    public let message: String
    public let rawHex: String?
    
    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        category: BLELogCategory,
        device: String,
        deviceID: String? = nil,
        message: String,
        rawHex: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.device = device
        self.deviceID = deviceID
        self.message = message
        self.rawHex = rawHex
    }
    
    /// Single-line, grep-friendly formatted log representation written to disk.
    public var formattedLine: String {
        let ts = Self.formatTimestamp(timestamp)
        let idSuffix = deviceID.map { " (\($0.prefix(8)))" } ?? ""
        let hexSuffix = rawHex.map { " | hex=\($0)" } ?? ""
        return "\(ts) [\(category.rawValue)] \(device)\(idSuffix) \(message)\(hexSuffix)"
    }
    
    private static func formatTimestamp(_ date: Date) -> String {
        date.ISO8601Format(
            Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        )
    }
}

/// Metadata describing a persisted BLE diagnostic `.log` file on disk.
nonisolated public struct BLELogFileInfo: Identifiable, Sendable, Equatable {
    public var id: URL { url }
    public let url: URL
    public let filename: String
    public let createdAt: Date
    public let sizeBytes: Int64
    public let isCurrentSession: Bool
    
    public init(url: URL, filename: String, createdAt: Date, sizeBytes: Int64, isCurrentSession: Bool) {
        self.url = url
        self.filename = filename
        self.createdAt = createdAt
        self.sizeBytes = sizeBytes
        self.isCurrentSession = isCurrentSession
    }
    
    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

// MARK: - Background Buffered File Writer Actor

/// Off-main-thread buffered writer that persists every BLE log line to a per-session `.log` file
/// and enforces rolling file count & byte-size retention without blocking CoreBluetooth callbacks.
internal actor BLEDiagnosticsFileWriter {
    private let directory: URL
    private let maxFiles: Int
    private let maxTotalBytes: Int64
    private let flushThresholdBytes: Int
    private let flushInterval: Duration
    
    private var currentFileURL: URL
    private var buffer: [String] = []
    private var bufferedBytes: Int = 0
    private var scheduledFlushTask: Task<Void, Never>?
    private var fileInitialized = false
    
    init(
        directory: URL,
        sessionStart: Date = Date(),
        maxFiles: Int = 15,
        maxTotalBytes: Int64 = 50 * 1024 * 1024,
        flushThresholdBytes: Int = 32 * 1024,
        flushInterval: Duration = .seconds(2)
    ) {
        self.directory = directory
        self.maxFiles = max(1, maxFiles)
        self.maxTotalBytes = max(1024, maxTotalBytes)
        self.flushThresholdBytes = max(512, flushThresholdBytes)
        self.flushInterval = flushInterval
        self.currentFileURL = directory.appendingPathComponent(Self.makeFilename(for: sessionStart))
    }
    
    func activeFileURL() -> URL {
        currentFileURL
    }
    
    func append(line: String, flushImmediately: Bool) {
        buffer.append(line)
        bufferedBytes += line.utf8.count + 1
        
        if flushImmediately || bufferedBytes >= flushThresholdBytes {
            flush()
        } else if scheduledFlushTask == nil {
            let interval = flushInterval
            scheduledFlushTask = Task {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                self.flush()
            }
        }
    }
    
    func flush() {
        scheduledFlushTask?.cancel()
        scheduledFlushTask = nil
        
        guard !buffer.isEmpty else {
            ensureFileCreatedIfNeeded()
            return
        }
        
        let payloadText = buffer.joined(separator: "\n") + "\n"
        buffer.removeAll(keepingCapacity: true)
        bufferedBytes = 0
        
        do {
            ensureFileCreatedIfNeeded()
            guard let data = payloadText.data(using: .utf8) else { return }
            let handle = try FileHandle(forWritingTo: currentFileURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            pruneOldLogs()
        } catch {
            // Silently ignore disk write errors so BLE telemetry is never disrupted.
        }
    }
    
    func listLogFiles() -> [BLELogFileInfo] {
        flush()
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        
        let logs = urls.filter { $0.pathExtension.lowercased() == "log" }.compactMap { url -> BLELogFileInfo? in
            let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])
            let created = values?.creationDate ?? values?.contentModificationDate ?? Date.distantPast
            let size = Int64(values?.fileSize ?? 0)
            return BLELogFileInfo(
                url: url,
                filename: url.lastPathComponent,
                createdAt: created,
                sizeBytes: size,
                isCurrentSession: url.standardizedFileURL == currentFileURL.standardizedFileURL
            )
        }
        
        return logs.sorted { lhs, rhs in
            if lhs.isCurrentSession != rhs.isCurrentSession {
                return lhs.isCurrentSession
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.filename > rhs.filename
        }
    }
    
    func readLogText(url: URL, maxBytes: Int = 512 * 1024) -> String {
        if url.standardizedFileURL == currentFileURL.standardizedFileURL {
            flush()
        }
        guard let data = try? Data(contentsOf: url) else {
            return ""
        }
        if data.count <= maxBytes {
            return String(decoding: data, as: UTF8.self)
        }
        let tail = data.suffix(maxBytes)
        let notice = "… (showing last \(ByteCountFormatter.string(fromByteCount: Int64(maxBytes), countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)); share file for complete log) …\n"
        return notice + String(decoding: tail, as: UTF8.self)
    }
    
    func deleteOlderLogs() {
        let fm = FileManager.default
        let files = listLogFiles()
        for file in files where !file.isCurrentSession {
            try? fm.removeItem(at: file.url)
        }
    }
    
    func deleteLog(url: URL) {
        guard url.standardizedFileURL != currentFileURL.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
    
    // MARK: - Private Helpers
    
    private func ensureFileCreatedIfNeeded() {
        guard !fileInitialized else { return }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: currentFileURL.path) {
                let header = Self.sessionHeader()
                try header.write(to: currentFileURL, atomically: true, encoding: .utf8)
            }
            fileInitialized = true
            pruneOldLogs()
        } catch {
            // Ignore directory/file creation failures gracefully
        }
    }
    
    private func pruneOldLogs() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        
        struct Entry {
            let url: URL
            let date: Date
            let size: Int64
            let isCurrent: Bool
        }
        
        var entries: [Entry] = urls
            .filter { $0.pathExtension.lowercased() == "log" }
            .map { url in
                let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])
                let date = values?.creationDate ?? values?.contentModificationDate ?? Date.distantPast
                let size = Int64(values?.fileSize ?? 0)
                return Entry(
                    url: url,
                    date: date,
                    size: size,
                    isCurrent: url.standardizedFileURL == currentFileURL.standardizedFileURL
                )
            }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date < rhs.date } // oldest first
                return lhs.url.lastPathComponent < rhs.url.lastPathComponent
            }
        
        var totalSize = entries.reduce(Int64(0)) { $0 + $1.size }
        
        // Remove oldest non-current files while count > maxFiles or totalSize > maxTotalBytes
        var idx = 0
        while idx < entries.count && (entries.count > maxFiles || totalSize > maxTotalBytes) {
            if entries[idx].isCurrent {
                idx += 1
                continue
            }
            let removed = entries.remove(at: idx)
            totalSize -= removed.size
            try? fm.removeItem(at: removed.url)
        }
    }
    
    private static func makeFilename(for date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let suffix = UUID().uuidString.prefix(4).lowercased()
        return "ble-\(df.string(from: date))-\(suffix).log"
    }
    
    private static func sessionHeader() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        let started = Date().ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        return """
        # FitnessDeviceLab BLE Diagnostics Log
        # Started: \(started)
        # App: \(version) (\(build)) | OS: \(os)
        # Format: <ISO8601> [<CATEGORY>] <Device> (<UUID8>) <Message> [| hex=<bytes>]
        
        """
    }
}

// MARK: - Main-Actor Observable Logger Facade

/// Always-on CoreBluetooth diagnostic logger that mirrors events to `os.Logger`,
/// keeps a bounded in-memory ring buffer for live inspection, and persists every
/// event asynchronously to rotating `.log` files in `Documents/BLELogs/`.
@Observable
@MainActor
public final class BLEDiagnosticsLogger {
    public static let shared = BLEDiagnosticsLogger()
    
    private static let osLogger = Logger(subsystem: "com.fitnessdevicelab", category: "BLE")
    private let writer: BLEDiagnosticsFileWriter
    private let maxInMemoryEntries: Int
    
    private(set) public var recentEntries: [BLELogEntry] = []
    private(set) public var totalLoggedCount: Int = 0
    public let currentLogURL: URL
    
    private nonisolated static func defaultDirectoryURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("BLELogs", isDirectory: true)
    }
    
    private init(
        directory: URL = BLEDiagnosticsLogger.defaultDirectoryURL(),
        maxInMemoryEntries: Int = 1000,
        maxFiles: Int = 15,
        maxTotalBytes: Int64 = 50 * 1024 * 1024,
        flushThresholdBytes: Int = 32 * 1024,
        flushInterval: Duration = .seconds(2)
    ) {
        self.maxInMemoryEntries = maxInMemoryEntries
        let start = Date()
        let writer = BLEDiagnosticsFileWriter(
            directory: directory,
            sessionStart: start,
            maxFiles: maxFiles,
            maxTotalBytes: maxTotalBytes,
            flushThresholdBytes: flushThresholdBytes,
            flushInterval: flushInterval
        )
        self.writer = writer
        // Synchronous snapshot of the initial session URL for immediate UI display/sharing
        self.currentLogURL = directory.appendingPathComponent("pending.log")
        Task {
            let resolvedURL = await writer.activeFileURL()
            await MainActor.run {
                self._resolvedLogURL = resolvedURL
            }
        }
    }
    
    private var _resolvedLogURL: URL?
    
    /// Resolved URL of the active session's `.log` file on disk.
    public var activeLogFileURL: URL {
        _resolvedLogURL ?? currentLogURL
    }
    
    /// Isolated instance backed by a temporary directory for deterministic unit tests.
    internal static func createForTesting(
        directory: URL,
        maxInMemoryEntries: Int = 200,
        maxFiles: Int = 15,
        maxTotalBytes: Int64 = 50 * 1024 * 1024,
        flushThresholdBytes: Int = 32 * 1024,
        flushInterval: Duration = .milliseconds(50)
    ) -> BLEDiagnosticsLogger {
        BLEDiagnosticsLogger(
            directory: directory,
            maxInMemoryEntries: maxInMemoryEntries,
            maxFiles: maxFiles,
            maxTotalBytes: maxTotalBytes,
            flushThresholdBytes: flushThresholdBytes,
            flushInterval: flushInterval
        )
    }
    
    // MARK: - Logging API
    
    public func log(
        _ category: BLELogCategory,
        device: String,
        deviceID: UUID? = nil,
        message: String,
        rawData: Data? = nil
    ) {
        let hex = rawData.map { Self.hexString(from: $0) }
        let entry = BLELogEntry(
            timestamp: Date(),
            category: category,
            device: device,
            deviceID: deviceID?.uuidString,
            message: message,
            rawHex: hex
        )
        
        totalLoggedCount += 1
        recentEntries.append(entry)
        if recentEntries.count > maxInMemoryEntries {
            recentEntries.removeFirst(recentEntries.count - maxInMemoryEntries)
        }
        
        let line = entry.formattedLine
        let urgent = (category == .error || category == .connection || category == .tx)
        
        if category == .error {
            Self.osLogger.error("\(line, privacy: .public)")
        } else if category != .rx {
            Self.osLogger.info("\(line, privacy: .public)")
        }
        
        let writer = self.writer
        Task.detached(priority: .utility) {
            await writer.append(line: line, flushImmediately: urgent)
        }
    }
    
    /// Flushes any buffered lines to disk and returns the active session log URL.
    @discardableResult
    public func flushNow() async -> URL {
        await writer.flush()
        let url = await writer.activeFileURL()
        _resolvedLogURL = url
        return url
    }
    
    public func listLogFiles() async -> [BLELogFileInfo] {
        let files = await writer.listLogFiles()
        if let active = files.first(where: \.isCurrentSession) {
            _resolvedLogURL = active.url
        }
        return files
    }
    
    public func readLogText(url: URL) async -> String {
        await writer.readLogText(url: url)
    }
    
    public func clearInMemoryEntries() {
        recentEntries.removeAll()
    }
    
    public func deleteOlderLogs() async {
        await writer.deleteOlderLogs()
    }
    
    public func deleteLog(url: URL) async {
        await writer.deleteLog(url: url)
    }
    
    // MARK: - Formatting Helpers
    
    public nonisolated static func hexString(from data: Data) -> String {
        data.map { String(format: "%02hhx", $0) }.joined(separator: " ")
    }
    
    public nonisolated static func describeError(_ error: Error) -> String {
        let ns = error as NSError
        return "\(ns.domain)(\(ns.code)): \(ns.localizedDescription)"
    }
    
    public nonisolated static func describeState(_ state: CBManagerState) -> String {
        switch state {
        case .unknown: return "unknown"
        case .resetting: return "resetting"
        case .unsupported: return "unsupported"
        case .unauthorized: return "unauthorized"
        case .poweredOff: return "poweredOff"
        case .poweredOn: return "poweredOn"
        @unknown default: return "state(\(state.rawValue))"
        }
    }
    
    public nonisolated static func describePeripheralState(_ state: CBPeripheralState) -> String {
        switch state {
        case .disconnected: return "disconnected"
        case .connecting: return "connecting"
        case .connected: return "connected"
        case .disconnecting: return "disconnecting"
        @unknown default: return "state(\(state.rawValue))"
        }
    }
    
    public nonisolated static func describeProperties(_ props: CBCharacteristicProperties) -> String {
        var parts: [String] = []
        if props.contains(.broadcast) { parts.append("broadcast") }
        if props.contains(.read) { parts.append("read") }
        if props.contains(.writeWithoutResponse) { parts.append("writeNoResp") }
        if props.contains(.write) { parts.append("write") }
        if props.contains(.notify) { parts.append("notify") }
        if props.contains(.indicate) { parts.append("indicate") }
        if props.contains(.authenticatedSignedWrites) { parts.append("signedWrite") }
        if props.contains(.extendedProperties) { parts.append("ext") }
        return parts.isEmpty ? "none" : parts.joined(separator: ",")
    }
}
