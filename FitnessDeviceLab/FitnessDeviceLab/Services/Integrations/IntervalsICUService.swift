import Foundation

/// Minimal HTTP transport abstraction enabling deterministic offline testing of `IntervalsICUService`.
public nonisolated protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

/// Default `URLSession`-backed HTTP transport.
public nonisolated struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession
    
    public init(session: URLSession = .shared) {
        self.session = session
    }
    
    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

/// Authenticated Intervals.icu athlete summary returned when verifying credentials.
public nonisolated struct IntervalsAthleteProfile: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Receipt returned by Intervals.icu after successfully uploading a completed activity file.
public nonisolated struct IntervalsUploadReceipt: Codable, Sendable, Equatable {
    public let activityID: String
    public let athleteID: String?
    
    public init(activityID: String, athleteID: String? = nil) {
        self.activityID = activityID
        self.athleteID = athleteID
    }
}

/// A planned workout downloaded from an athlete's Intervals.icu calendar.
public nonisolated struct IntervalsPlannedWorkout: Codable, Identifiable, Sendable, Equatable {
    public let id: Int
    /// Local calendar date key (`yyyy-MM-dd`) preserved directly from `start_date_local` so day placement never shifts across timezones.
    public let dayKey: String
    public let startDateLocal: Date
    public let name: String
    public let description: String
    public let sportType: String
    public let movingTimeSeconds: TimeInterval?
    public let plannedTSS: Double?
    public let workoutFileName: String?
    public let rawZWOData: Data?
    
    public init(
        id: Int,
        dayKey: String,
        startDateLocal: Date,
        name: String,
        description: String,
        sportType: String = "Ride",
        movingTimeSeconds: TimeInterval? = nil,
        plannedTSS: Double? = nil,
        workoutFileName: String? = nil,
        rawZWOData: Data? = nil
    ) {
        self.id = id
        self.dayKey = dayKey
        self.startDateLocal = startDateLocal
        self.name = name
        self.description = description
        self.sportType = sportType
        self.movingTimeSeconds = movingTimeSeconds
        self.plannedTSS = plannedTSS
        self.workoutFileName = workoutFileName
        self.rawZWOData = rawZWOData
    }
    
    /// Decodes the embedded `.zwo`/`.mrc`/`.erg` payload into an executable `StructuredWorkout` if present.
    @MainActor
    public func parsedStructuredWorkout(userFTP: Double = 250.0) -> StructuredWorkout? {
        guard let data = rawZWOData, !data.isEmpty else { return nil }
        let fileName = workoutFileName ?? "\(name).zwo"
        guard let parsed = try? WorkoutFileCodec.parse(data: data, fileName: fileName, userFTP: userFTP) else {
            return nil
        }
        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? parsed.name : name
        let resolvedDesc = description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? parsed.description : description
        return StructuredWorkout(
            name: resolvedName,
            description: resolvedDesc,
            steps: parsed.steps
        )
    }
}

/// Errors produced by `IntervalsICUService`.
public nonisolated enum IntervalsICUError: LocalizedError, Sendable, Equatable {
    case notConfigured
    case invalidCredentials
    case httpError(statusCode: Int, message: String)
    case invalidResponse
    case missingWorkoutFile
    case unreadableActivityFile
    
    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Add your Intervals.icu API key in Settings to sync workouts."
        case .invalidCredentials:
            return "Intervals.icu rejected your API key or Athlete ID. Check your credentials in Settings."
        case .httpError(let code, let message):
            let suffix = message.isEmpty ? "" : ": \(message)"
            return "Intervals.icu error (HTTP \(code))\(suffix)"
        case .invalidResponse:
            return "Received an unexpected response from Intervals.icu."
        case .missingWorkoutFile:
            return "This planned Intervals.icu event does not include a downloadable workout structure."
        case .unreadableActivityFile:
            return "Could not read the exported activity file for upload."
        }
    }
}

/// Protocol for talking to Intervals.icu so ViewModels stay decoupled and testable offline.
public nonisolated protocol IntervalsICUClientProtocol: Sendable {
    func testConnection(apiKey: String, athleteID: String) async throws -> IntervalsAthleteProfile
    func fetchPlannedWorkouts(
        fromDayKey oldest: String,
        toDayKey newest: String,
        apiKey: String,
        athleteID: String
    ) async throws -> [IntervalsPlannedWorkout]
    func downloadWorkoutData(eventID: Int, apiKey: String, athleteID: String) async throws -> Data
    func uploadActivity(
        fileURL: URL,
        name: String,
        description: String?,
        externalID: String?,
        apiKey: String,
        athleteID: String
    ) async throws -> IntervalsUploadReceipt
}

/// Official REST API client for Intervals.icu using HTTP Basic Auth (`API_KEY:<key>`).
public nonisolated final class IntervalsICUService: IntervalsICUClientProtocol, Sendable {
    public static let shared = IntervalsICUService()
    
    private let baseURL: URL
    private let transport: any HTTPTransport
    
    public init(
        baseURL: URL? = nil,
        transport: any HTTPTransport = URLSessionHTTPTransport()
    ) {
        if let baseURL {
            self.baseURL = baseURL
        } else {
            var components = URLComponents()
            components.scheme = "https"
            components.host = "intervals.icu"
            components.path = "/api/v1"
            self.baseURL = components.url ?? URL(fileURLWithPath: "/")
        }
        self.transport = transport
    }
    
    // MARK: - Helpers
    
    /// Builds the HTTP Basic Auth header value (`Basic base64("API_KEY:<key>")`).
    public static func authorizationHeader(apiKey: String) -> String {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = Data("API_KEY:\(trimmed)".utf8).base64EncodedString()
        return "Basic \(token)"
    }
    
    /// Normalizes a user-provided Athlete ID, falling back to `"0"` (the authenticated API key owner).
    public static func normalizedAthleteID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "0" : trimmed
    }
    
    // MARK: - API Methods
    
    public func testConnection(apiKey: String, athleteID: String) async throws -> IntervalsAthleteProfile {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw IntervalsICUError.notConfigured }
        
        let athlete = Self.normalizedAthleteID(athleteID)
        let url = try buildURL(pathComponents: ["athlete", athlete], queryItems: [])
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(Self.authorizationHeader(apiKey: trimmedKey), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        let data = try await perform(request)
        guard let dto = try? JSONDecoder().decode(AthleteResponseDTO.self, from: data) else {
            throw IntervalsICUError.invalidResponse
        }
        let resolvedName = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return IntervalsAthleteProfile(
            id: dto.id ?? athlete,
            name: (resolvedName?.isEmpty == false ? resolvedName : nil) ?? dto.id ?? "Athlete"
        )
    }
    
    public func fetchPlannedWorkouts(
        fromDayKey oldest: String,
        toDayKey newest: String,
        apiKey: String,
        athleteID: String
    ) async throws -> [IntervalsPlannedWorkout] {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw IntervalsICUError.notConfigured }
        
        let athlete = Self.normalizedAthleteID(athleteID)
        let queryItems = [
            URLQueryItem(name: "oldest", value: oldest),
            URLQueryItem(name: "newest", value: newest),
            URLQueryItem(name: "category", value: "WORKOUT"),
            URLQueryItem(name: "ext", value: "zwo"),
            URLQueryItem(name: "resolve", value: "true")
        ]
        let url = try buildURL(pathComponents: ["athlete", athlete, "events"], queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(Self.authorizationHeader(apiKey: trimmedKey), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        
        let data = try await perform(request)
        guard let events = try? JSONDecoder().decode([CalendarEventDTO].self, from: data) else {
            throw IntervalsICUError.invalidResponse
        }
        
        return events.compactMap { dto -> IntervalsPlannedWorkout? in
            guard let id = dto.id,
                  let rawStart = dto.startDateLocal,
                  let (dayKey, parsedDate) = Self.parseLocalStartDate(rawStart) else {
                return nil
            }
            let zwoData = dto.workoutFileBase64.flatMap { Data(base64Encoded: $0) }
            let trimmedName = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return IntervalsPlannedWorkout(
                id: id,
                dayKey: dayKey,
                startDateLocal: parsedDate,
                name: trimmedName.isEmpty ? "Planned Workout" : trimmedName,
                description: dto.description ?? "",
                sportType: dto.type ?? "Ride",
                movingTimeSeconds: dto.movingTime.map(TimeInterval.init),
                plannedTSS: dto.icuTrainingLoad,
                workoutFileName: dto.workoutFilename,
                rawZWOData: zwoData
            )
        }
        .sorted { lhs, rhs in
            if lhs.dayKey != rhs.dayKey { return lhs.dayKey < rhs.dayKey }
            if lhs.startDateLocal != rhs.startDateLocal { return lhs.startDateLocal < rhs.startDateLocal }
            return lhs.id < rhs.id
        }
    }
    
    public func downloadWorkoutData(eventID: Int, apiKey: String, athleteID: String) async throws -> Data {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw IntervalsICUError.notConfigured }
        
        let athlete = Self.normalizedAthleteID(athleteID)
        let url = try buildURL(
            pathComponents: ["athlete", athlete, "events", "\(eventID)", "download.zwo"],
            queryItems: [URLQueryItem(name: "resolve", value: "true")]
        )
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(Self.authorizationHeader(apiKey: trimmedKey), forHTTPHeaderField: "Authorization")
        
        let data = try await perform(request)
        guard !data.isEmpty else { throw IntervalsICUError.missingWorkoutFile }
        return data
    }
    
    public func uploadActivity(
        fileURL: URL,
        name: String,
        description: String?,
        externalID: String?,
        apiKey: String,
        athleteID: String
    ) async throws -> IntervalsUploadReceipt {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw IntervalsICUError.notConfigured }
        guard let fileData = try? Data(contentsOf: fileURL), !fileData.isEmpty else {
            throw IntervalsICUError.unreadableActivityFile
        }
        
        let athlete = Self.normalizedAthleteID(athleteID)
        var queryItems = [URLQueryItem(name: "name", value: name)]
        if let description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "description", value: description))
        }
        if let externalID, !externalID.isEmpty {
            queryItems.append(URLQueryItem(name: "external_id", value: externalID))
        }
        
        let url = try buildURL(pathComponents: ["athlete", athlete, "activities"], queryItems: queryItems)
        let boundary = "FitnessDeviceLab-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(Self.authorizationHeader(apiKey: trimmedKey), forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Self.buildMultipartBody(
            fileData: fileData,
            fileName: fileURL.lastPathComponent,
            boundary: boundary
        )
        
        let responseData = try await perform(request)
        
        // Intervals.icu may return either an array of receipts or a single receipt object
        if let list = try? JSONDecoder().decode([UploadResponseDTO].self, from: responseData),
           let first = list.first,
           let id = first.id {
            return IntervalsUploadReceipt(activityID: id, athleteID: first.icuAthleteId)
        }
        if let single = try? JSONDecoder().decode(UploadResponseDTO.self, from: responseData),
           let id = single.id {
            return IntervalsUploadReceipt(activityID: id, athleteID: single.icuAthleteId)
        }
        
        // 200/201 with empty/duplicate body still indicates success
        return IntervalsUploadReceipt(activityID: externalID ?? fileURL.lastPathComponent, athleteID: athlete)
    }
    
    // MARK: - Internal Builders
    
    internal static func buildMultipartBody(fileData: Data, fileName: String, boundary: String) -> Data {
        let safeFileName = fileName.replacingOccurrences(of: "\"", with: "_")
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeFileName)\"\r\n".utf8))
        body.append(Data("Content-Type: application/octet-stream\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
    
    internal static func parseLocalStartDate(_ raw: String, calendar: Calendar = .current) -> (dayKey: String, date: Date)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return nil }
        let dayKey = String(trimmed.prefix(10))
        let parts = dayKey.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        
        var hour = 0
        var minute = 0
        var second = 0
        if let tIndex = trimmed.firstIndex(of: "T") {
            let timePart = trimmed[trimmed.index(after: tIndex)...]
            let timeTokens = timePart.prefix(8).split(separator: ":")
            if timeTokens.count >= 2 {
                hour = Int(timeTokens[0]) ?? 0
                minute = Int(timeTokens[1]) ?? 0
                if timeTokens.count >= 3 {
                    second = Int(timeTokens[2]) ?? 0
                }
            }
        }
        
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        guard let date = calendar.date(from: components) else { return nil }
        return (dayKey, date)
    }
    
    private func buildURL(pathComponents: [String], queryItems: [URLQueryItem]) throws -> URL {
        var url = baseURL
        for component in pathComponents {
            url = url.appendingPathComponent(component)
        }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw IntervalsICUError.invalidResponse
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let finalURL = components.url else {
            throw IntervalsICUError.invalidResponse
        }
        return finalURL
    }
    
    private func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw IntervalsICUError.invalidResponse
        }
        switch http.statusCode {
        case 200...299:
            return data
        case 401, 403:
            throw IntervalsICUError.invalidCredentials
        default:
            let message = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw IntervalsICUError.httpError(statusCode: http.statusCode, message: String(message.prefix(160)))
        }
    }
}

// MARK: - Wire DTOs

private nonisolated struct AthleteResponseDTO: Decodable {
    let id: String?
    let name: String?
}

private nonisolated struct CalendarEventDTO: Decodable {
    let id: Int?
    let startDateLocal: String?
    let type: String?
    let category: String?
    let name: String?
    let description: String?
    let movingTime: Int?
    let icuTrainingLoad: Double?
    let workoutFilename: String?
    let workoutFileBase64: String?
    
    enum CodingKeys: String, CodingKey {
        case id
        case startDateLocal = "start_date_local"
        case type
        case category
        case name
        case description
        case movingTime = "moving_time"
        case icuTrainingLoad = "icu_training_load"
        case workoutFilename = "workout_filename"
        case workoutFileBase64 = "workout_file_base64"
    }
}

private nonisolated struct UploadResponseDTO: Decodable {
    let id: String?
    let icuAthleteId: String?
    
    enum CodingKeys: String, CodingKey {
        case id
        case icuAthleteId = "icu_athlete_id"
    }
}
