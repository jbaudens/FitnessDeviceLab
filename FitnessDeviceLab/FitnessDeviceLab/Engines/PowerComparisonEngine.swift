import Foundation

public struct ComparisonPoint: Identifiable {
    public let id = UUID()
    public let timestamp: Date
    public let elapsedSeconds: TimeInterval
    public let powerA: Int?
    public let powerB: Int?
    
    public var delta: Int? {
        guard let a = powerA, let b = powerB else { return nil }
        return a - b
    }
    
    public var percentDelta: Double? {
        guard let a = powerA, let b = powerB, b > 0 else { return nil }
        return (Double(a - b) / Double(b)) * 100.0
    }
}

public struct DetectedInterval: Identifiable {
    public let id = UUID()
    public let startSeconds: TimeInterval
    public let endSeconds: TimeInterval
    public let duration: TimeInterval
    public let avgPowerA: Double
    public let avgPowerB: Double
    
    public var delta: Double { avgPowerA - avgPowerB }
    public var percentDelta: Double {
        guard avgPowerB > 0 else { return 0 }
        return (delta / avgPowerB) * 100.0
    }
    public var intensity: Int { Int(avgPowerB) }
}

public struct ComparisonSummary {
    public let avgPowerA: Double
    public let avgPowerB: Double
    public let maxPowerA: Int
    public let maxPowerB: Int
    public let avgDelta: Double
    public let maxDelta: Int
    public let totalPoints: Int
    public let divergencePoints: Int 
    public let detectedIntervals: [DetectedInterval]
}

public class PowerComparisonEngine {
    
    public static func alignAndCompare(pointsA: [Trackpoint], pointsB: [Trackpoint]) -> [ComparisonPoint] {
        let sortedA = pointsA.sorted { $0.time < $1.time }
        let sortedB = pointsB.sorted { $0.time < $1.time }
        
        guard let startA = sortedA.first?.time, let startB = sortedB.first?.time,
              let endA = sortedA.last?.time, let endB = sortedB.last?.time else {
            return []
        }
        
        let startTime = max(startA, startB)
        let endTime = min(endA, endB)
        guard startTime <= endTime else { return [] }
        
        var comparisonPoints: [ComparisonPoint] = []
        var cursorA = 0
        var cursorB = 0
        var currentTime = startTime
        while currentTime <= endTime {
            let pA = findClosestPower(at: currentTime, in: sortedA, cursor: &cursorA)
            let pB = findClosestPower(at: currentTime, in: sortedB, cursor: &cursorB)
            
            let elapsed = currentTime.timeIntervalSince(startTime)
            comparisonPoints.append(ComparisonPoint(timestamp: currentTime, elapsedSeconds: elapsed, powerA: pA, powerB: pB))
            currentTime = currentTime.addingTimeInterval(1.0)
        }
        
        return comparisonPoints
    }
    
    public static func summarize(points: [ComparisonPoint]) -> ComparisonSummary {
        let validPairs = points.compactMap { pt -> (a: Int, b: Int, delta: Int, percentDelta: Double)? in
            guard let a = pt.powerA, let b = pt.powerB, let d = pt.delta else { return nil }
            return (a: a, b: b, delta: d, percentDelta: pt.percentDelta ?? 0)
        }
        
        guard !validPairs.isEmpty else {
            return ComparisonSummary(
                avgPowerA: 0, avgPowerB: 0, maxPowerA: 0, maxPowerB: 0, 
                avgDelta: 0, maxDelta: 0, totalPoints: 0, divergencePoints: 0, 
                detectedIntervals: []
            )
        }
        
        let count = Double(validPairs.count)
        let avgA = validPairs.map { Double($0.a) }.reduce(0, +) / count
        let avgB = validPairs.map { Double($0.b) }.reduce(0, +) / count
        let maxA = validPairs.map { $0.a }.max() ?? 0
        let maxB = validPairs.map { $0.b }.max() ?? 0
        
        let avgDelta = validPairs.map { Double(abs($0.delta)) }.reduce(0, +) / count
        let maxDelta = validPairs.map { abs($0.delta) }.max() ?? 0
        
        let divergenceCount = validPairs.filter { abs($0.percentDelta) > 5.0 }.count
        
        let intervals = detectIntervals(in: points)
        
        return ComparisonSummary(
            avgPowerA: avgA,
            avgPowerB: avgB,
            maxPowerA: maxA,
            maxPowerB: maxB,
            avgDelta: avgDelta,
            maxDelta: maxDelta,
            totalPoints: validPairs.count,
            divergencePoints: divergenceCount,
            detectedIntervals: intervals
        )
    }
    
    public static func detectIntervals(in points: [ComparisonPoint]) -> [DetectedInterval] {
        let windowSize = 5
        let minDuration: TimeInterval = 15.0
        guard points.count >= windowSize else { return [] }
        
        var intervals: [DetectedInterval] = []
        var currentStart: ComparisonPoint?
        var currentBasePower: Double?
        
        func finalizeInterval(end: ComparisonPoint) {
            guard let start = currentStart else { return }
            let duration = end.elapsedSeconds - start.elapsedSeconds
            if duration >= minDuration {
                let intervalPoints = points.filter { $0.elapsedSeconds >= start.elapsedSeconds && $0.elapsedSeconds <= end.elapsedSeconds }
                guard !intervalPoints.isEmpty else { return }
                
                let powerAValues = intervalPoints.compactMap { $0.powerA }.map(Double.init)
                let powerBValues = intervalPoints.compactMap { $0.powerB }.map(Double.init)
                guard !powerAValues.isEmpty || !powerBValues.isEmpty else { return }
                
                let avgA = powerAValues.isEmpty ? 0.0 : powerAValues.reduce(0, +) / Double(powerAValues.count)
                let avgB = powerBValues.isEmpty ? 0.0 : powerBValues.reduce(0, +) / Double(powerBValues.count)
                
                intervals.append(DetectedInterval(
                    startSeconds: start.elapsedSeconds,
                    endSeconds: end.elapsedSeconds,
                    duration: duration,
                    avgPowerA: avgA,
                    avgPowerB: avgB
                ))
            }
        }
        
        for i in 0...(points.count - windowSize) {
            let slice = points[i..<(i + windowSize)]
            let validSlicePower = slice.compactMap { $0.powerB }.map(Double.init)
            let avgPower = validSlicePower.isEmpty ? 0.0 : validSlicePower.reduce(0, +) / Double(validSlicePower.count)
            
            if let base = currentBasePower {
                let powerDiff = abs(avgPower - base)
                let percentDiff = base > 0 ? (powerDiff / base) : 0.0
                
                if powerDiff > 30 || percentDiff > 0.15 {
                    finalizeInterval(end: points[i])
                    currentStart = points[i]
                    currentBasePower = avgPower
                }
            } else {
                currentStart = points[i]
                currentBasePower = avgPower
            }
        }
        
        if let lastPoint = points.last {
            finalizeInterval(end: lastPoint)
        }
        
        return intervals
    }
    
    private static func findClosestPower(at time: Date, in points: [Trackpoint], cursor: inout Int) -> Int? {
        guard !points.isEmpty else { return nil }
        let threshold: TimeInterval = 2.0
        
        // Advance cursor to the first point within the 2-second lookback window
        while cursor < points.count && time.timeIntervalSince(points[cursor].time) >= threshold {
            cursor += 1
        }
        
        // 1. Prefer the first point within +/- 0.5s of target time
        var idx = cursor
        while idx < points.count && points[idx].time.timeIntervalSince(time) < 0.5 {
            if abs(points[idx].time.timeIntervalSince(time)) < 0.5 {
                if let power = points[idx].power {
                    return power
                }
                break
            }
            idx += 1
        }
        
        // 2. Fallback to the most recent point <= time within threshold
        var lastKnownPower: Int?
        var scan = cursor
        while scan < points.count && points[scan].time <= time {
            if time.timeIntervalSince(points[scan].time) < threshold {
                lastKnownPower = points[scan].power
            }
            scan += 1
        }
        return lastKnownPower
    }
}
