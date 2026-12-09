import Foundation

/// A TCX (Training Center XML) exporter for activity data.
/// Compatible with Garmin Connect, Strava, and other platforms.
public class TCXExporter {
    
    public init() {}
    
    /// Encodes activity data to a TCX XML string without performing file I/O.
    public func encodeXML(metadata: ExportMetadata, trackpoints: [Trackpoint], userWeight: Double, laps: [Lap] = []) throws -> String {
        guard let firstPoint = trackpoints.first, let lastPoint = trackpoints.last else {
            throw AppError.export(.noDataToExport)
        }
        
        let formatter = ISO8601DateFormatter()
        let startTimeStr = formatter.string(from: firstPoint.time)
        let totalWeight = userWeight + Constants.Physics.defaultBikeWeight // Bike weight offset
        
        // Precompute cumulative distance and speed once across all trackpoints
        var cumulativeDistances: [Double] = Array(repeating: 0.0, count: trackpoints.count)
        var speeds: [Double] = Array(repeating: 0.0, count: trackpoints.count)
        var runningDistance: Double = 0
        for i in 0..<trackpoints.count {
            let pt = trackpoints[i]
            let speed = pt.speed ?? PhysicsUtilities.estimateSpeed(power: Double(pt.power ?? 0), totalWeight: totalWeight)
            speeds[i] = speed
            if i > 0 {
                let dt = pt.time.timeIntervalSince(trackpoints[i - 1].time)
                if dt > 0 && dt < 10 {
                    runningDistance += speed * dt
                }
            }
            cumulativeDistances[i] = runningDistance
        }
        
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        xml += "<TrainingCenterDatabase xmlns=\"http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2\" xmlns:ns3=\"http://www.garmin.com/xmlschemas/ActivityExtension/v2\">\n"
        xml += "  <Activities>\n"
        xml += "    <Activity Sport=\"Biking\">\n"
        xml += "      <Id>\(startTimeStr)</Id>\n"
        
        let lapDescriptors: [(startTime: Date, endTime: Date, intensity: String, activeDuration: TimeInterval?)]
        if laps.isEmpty {
            lapDescriptors = [(firstPoint.time, lastPoint.time, "Active", nil)]
        } else {
            lapDescriptors = laps.map { lap in
                let end = lap.endTime ?? lastPoint.time
                let intensity = (lap.type == .recovery || lap.type == .cooldown) ? "Resting" : "Active"
                return (lap.startTime, end, intensity, lap.duration > 0 ? lap.duration : nil)
            }
        }
        
        for (lapIndex, lapDesc) in lapDescriptors.enumerated() {
            let isLastLap = lapIndex == lapDescriptors.count - 1
            let lapIndices = trackpoints.indices.filter { idx in
                let t = trackpoints[idx].time
                if isLastLap {
                    return t >= lapDesc.startTime && t <= lapDesc.endTime
                } else {
                    return t >= lapDesc.startTime && t < lapDesc.endTime
                }
            }
            
            guard let firstIdx = lapIndices.first, let lastIdx = lapIndices.last else { continue }
            
            let lapStartStr = formatter.string(from: lapDesc.startTime)
            let fallbackDuration = max(0, trackpoints[lastIdx].time.timeIntervalSince(trackpoints[firstIdx].time))
            let lapDurationSeconds = lapDesc.activeDuration ?? fallbackDuration
            let startDist = firstIdx > 0 ? cumulativeDistances[firstIdx - 1] : 0.0
            let lapDistance = max(0, cumulativeDistances[lastIdx] - startDist)
            
            xml += "      <Lap StartTime=\"\(lapStartStr)\">\n"
            xml += "        <TotalTimeSeconds>\(Int(round(lapDurationSeconds)))</TotalTimeSeconds>\n"
            xml += "        <DistanceMeters>\(String(format: "%.2f", lapDistance))</DistanceMeters>\n"
            xml += "        <Calories>0</Calories>\n"
            xml += "        <Intensity>\(lapDesc.intensity)</Intensity>\n"
            xml += "        <TriggerMethod>Manual</TriggerMethod>\n"
            xml += "        <Track>\n"
            
            for idx in lapIndices {
                let pt = trackpoints[idx]
                xml += "          <Trackpoint>\n"
                xml += "            <Time>\(formatter.string(from: pt.time))</Time>\n"
                xml += "            <DistanceMeters>\(String(format: "%.2f", cumulativeDistances[idx]))</DistanceMeters>\n"
                
                if let alt = pt.altitude {
                    xml += "            <AltitudeMeters>\(alt)</AltitudeMeters>\n"
                }
                
                if let hr = pt.hr {
                    xml += "            <HeartRateBpm><Value>\(hr)</Value></HeartRateBpm>\n"
                }
                
                if let cad = pt.cadence {
                    xml += "            <Cadence>\(cad)</Cadence>\n"
                }
                
                xml += "            <Extensions>\n"
                xml += "              <ns3:TPX>\n"
                xml += "                <ns3:Speed>\(String(format: "%.3f", speeds[idx]))</ns3:Speed>\n"
                if let pwr = pt.power {
                    xml += "                <ns3:Watts>\(pwr)</ns3:Watts>\n"
                }
                xml += "              </ns3:TPX>\n"
                xml += "            </Extensions>\n"
                xml += "          </Trackpoint>\n"
            }
            
            xml += "        </Track>\n"
            xml += "      </Lap>\n"
        }
        
        xml += "    </Activity>\n"
        xml += "  </Activities>\n"
        xml += "</TrainingCenterDatabase>"
        
        return xml
    }
    
    /// Encodes activity data to a TCX file and returns the URL to the generated file.
    /// - Parameters:
    ///   - metadata: Metadata for naming and identification.
    ///   - trackpoints: The recorded trackpoints.
    ///   - userWeight: User weight for speed estimation.
    ///   - laps: Recorded laps to partition the track.
    ///   - outputDirectory: Optional target directory (defaults to the user's Documents directory).
    /// - Returns: URL of the generated TCX file.
    public func encode(metadata: ExportMetadata, trackpoints: [Trackpoint], userWeight: Double, laps: [Lap] = [], outputDirectory: URL? = nil) throws -> URL {
        print("TCXExporter: Encoding \(trackpoints.count) points for \(metadata.workoutName)")
        guard let firstPoint = trackpoints.first else {
            throw AppError.export(.noDataToExport)
        }
        
        let xml = try encodeXML(metadata: metadata, trackpoints: trackpoints, userWeight: userWeight, laps: laps)
        
        let filename = FileNameGenerator.generate(metadata: metadata, startTime: firstPoint.time, extension: "tcx")
        guard let targetDirectory = outputDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw AppError.export(.failedToGenerate("Unable to locate documents directory."))
        }
        let fileURL = targetDirectory.appendingPathComponent(filename)
        
        do {
            try xml.write(to: fileURL, atomically: true, encoding: .utf8)
            return fileURL
        } catch {
            throw AppError.export(.failedToGenerate(error.localizedDescription))
        }
    }
}
