import Foundation
import FITSwiftSDK
import CoreBluetooth

/// A FIT file encoder using the official Garmin FIT Swift SDK.
class FitEncoder {
    
    init() {}
    
    private func mapManufacturer(_ name: String?) -> Manufacturer {
        guard let name = name?.lowercased() else { return .development }
        
        if name.contains("garmin") { return .garmin }
        if name.contains("wahoo") { return .wahooFitness }
        if name.contains("tacx") { return .tacx }
        if name.contains("stages") { return .stagesCycling }
        if name.contains("zwift") { return .zwift }
        if name.contains("magene") { return .magene }
        if name.contains("bryton") { return .bryton }
        if name.contains("sram") { return .sram }
        if name.contains("shimano") { return .shimano }
        if name.contains("hammerhead") { return .hammerhead }
        if name.contains("specialized") { return .specialized }
        if name.contains("whoop") { return .whoop }
        
        return .development // Fallback
    }
    
    func encode(trackpoints: [Trackpoint], laps: [Lap], hrSource: (any HeartRateProviding)?, powerSource: (any PowerProviding)?, userFTP: Double, userWeight: Double) throws -> Data {
        guard !trackpoints.isEmpty, 
              let startTime = trackpoints.first?.time,
              let endTime = trackpoints.last?.time else {
            throw AppError.export(.noDataToExport)
        }
        
        let encoder = Encoder()
        let totalWeight = userWeight + Constants.Physics.defaultBikeWeight // User + UCI limit bike
        
        // 1. File ID Message (Required first message)
        let fileId = FileIdMesg()
        try? fileId.setType(.activity)
        try? fileId.setManufacturer(.development)
        try? fileId.setProduct(1)
        try? fileId.setSerialNumber(UInt32(12345))
        try? fileId.setTimeCreated(DateTime(date: startTime))
        encoder.write(mesg: fileId)
        
        // 2. User Profile
        let user = UserProfileMesg()
        try? user.setWeight(Float64(userWeight))
        encoder.write(mesg: user)
        
        // 3. Sensor Info
        if let hr = hrSource as? HeartRateSensor {
            let info = DeviceInfoMesg()
            try? info.setTimestamp(DateTime(date: startTime))
            try? info.setDeviceIndex(UInt8(1))
            try? info.setDeviceType(120)
            try? info.setManufacturer(mapManufacturer(hr.manufacturerName))
            if let model = hr.modelNumber { try? info.setProductName(model) }
            encoder.write(mesg: info)
        }
        
        if let pwr = powerSource as? PowerSensor {
            let info = DeviceInfoMesg()
            try? info.setTimestamp(DateTime(date: startTime))
            try? info.setDeviceIndex(UInt8(2))
            try? info.setDeviceType(11)
            try? info.setManufacturer(mapManufacturer(pwr.manufacturerName))
            if let model = pwr.modelNumber { try? info.setProductName(model) }
            encoder.write(mesg: info)
        } else if let pwr = powerSource as? ControllableTrainer {
            let info = DeviceInfoMesg()
            try? info.setTimestamp(DateTime(date: startTime))
            try? info.setDeviceIndex(UInt8(2))
            try? info.setDeviceType(11)
            try? info.setManufacturer(mapManufacturer(pwr.manufacturerName))
            if let model = pwr.modelNumber { try? info.setProductName(model) }
            encoder.write(mesg: info)
        }
        
        // 4. Timer Events (Start)
        let startEvent = EventMesg()
        try? startEvent.setTimestamp(DateTime(date: startTime))
        try? startEvent.setEvent(.timer)
        try? startEvent.setEventType(.start)
        encoder.write(mesg: startEvent)
        
        // 5. Trackpoints & HRV (R-R intervals)
        var totalDistance: Double = 0
        var totalWorkJoules: Double = 0
        var activeTimerDuration: Double = 0
        var speeds: [Double] = []
        var cumulativeDistances: [Double] = []
        var cumulativeWorkJoules: [Double] = []
        
        for i in 0..<trackpoints.count {
            let pt = trackpoints[i]
            let record = RecordMesg()
            try? record.setTimestamp(DateTime(date: pt.time))
            
            if let hr = pt.hr { try? record.setHeartRate(UInt8(max(0, min(255, hr)))) }
            if let pwr = pt.power { try? record.setPower(UInt16(max(0, min(65535, pwr)))) }
            if let cad = pt.cadence { try? record.setCadence(UInt8(max(0, min(255, cad)))) }
            if let alt = pt.altitude { try? record.setAltitude(Float64(alt)) }
            
            // Power Balance (L/R)
            if let balance = pt.powerBalance {
                // SB20 balance is % Left. FIT standard for cycling is % Right with Bit 7 (0x80) set to 1.
                let rightPercent = 100.0 - balance
                let fitBalance = UInt8(max(0, min(round(rightPercent), 100))) | 0x80
                try? record.setLeftRightBalance(LeftRightBalance(fitBalance))
            }
            
            // Speed, Distance, and Work (Joules) Estimation
            let power = Double(max(0, pt.power ?? 0))
            let speed = pt.speed ?? PhysicsUtilities.estimateSpeed(power: power, totalWeight: totalWeight)
            speeds.append(speed)
            
            let dt: Double
            if i > 0 {
                let rawDt = pt.time.timeIntervalSince(trackpoints[i - 1].time)
                dt = (rawDt > 0 && rawDt < 10) ? rawDt : 0
            } else {
                dt = 1.0
            }
            if dt > 0 {
                if i > 0 {
                    totalDistance += speed * dt
                }
                totalWorkJoules += power * dt
                activeTimerDuration += dt
            }
            cumulativeDistances.append(totalDistance)
            cumulativeWorkJoules.append(totalWorkJoules)
            
            try? record.setSpeed(Float64(speed))
            try? record.setDistance(Float64(totalDistance))
            encoder.write(mesg: record)
            
            // Emit HRV R-R intervals (up to 5 values per HrvMesg per FIT profile spec)
            let validRRs = pt.rrIntervals.filter { $0 >= 0.2 && $0 <= 3.0 }
            if !validRRs.isEmpty {
                for chunkStart in stride(from: 0, to: validRRs.count, by: 5) {
                    let chunkEnd = min(chunkStart + 5, validRRs.count)
                    let hrvMesg = HrvMesg()
                    for (offset, rr) in validRRs[chunkStart..<chunkEnd].enumerated() {
                        try? hrvMesg.setTime(index: offset, value: Float64(rr))
                    }
                    encoder.write(mesg: hrvMesg)
                }
            }
        }
        
        // 6. Timer Events (Stop)
        let stopEvent = EventMesg()
        try? stopEvent.setTimestamp(DateTime(date: endTime))
        try? stopEvent.setEvent(.timer)
        try? stopEvent.setEventType(.stopAll)
        encoder.write(mesg: stopEvent)
        
        // 7. Laps
        for (lapIdx, lap) in laps.enumerated() {
            let lapMesg = LapMesg()
            let lapEnd = max(lap.startTime, lap.endTime ?? endTime)
            let isLastLap = lapIdx == laps.count - 1
            try? lapMesg.setStartTime(DateTime(date: lap.startTime))
            try? lapMesg.setTimestamp(DateTime(date: lapEnd))
            try? lapMesg.setTotalElapsedTime(Float64(max(0, lapEnd.timeIntervalSince(lap.startTime))))
            try? lapMesg.setTotalTimerTime(Float64(max(0, lap.duration)))
            try? lapMesg.setIntensity(mapIntensity(lap.type))
            
            let lapIndices = trackpoints.indices.filter { idx in
                let t = trackpoints[idx].time
                return isLastLap ? (t >= lap.startTime && t <= lapEnd) : (t >= lap.startTime && t < lapEnd)
            }
            let lapPoints = lapIndices.map { trackpoints[$0] }
            if let firstIdx = lapIndices.first, let lastIdx = lapIndices.last {
                let startDist = firstIdx > 0 ? cumulativeDistances[firstIdx - 1] : 0.0
                let lapDist = max(0, cumulativeDistances[lastIdx] - startDist)
                try? lapMesg.setTotalDistance(Float64(lapDist))
                
                let startWork = firstIdx > 0 ? cumulativeWorkJoules[firstIdx - 1] : 0.0
                let lapWorkJoules = max(0, cumulativeWorkJoules[lastIdx] - startWork)
                if lapWorkJoules > 0 {
                    try? lapMesg.setTotalWork(UInt32(min(Double(UInt32.max), round(lapWorkJoules))))
                    let lapKcal = lapWorkJoules / 1000.0
                    try? lapMesg.setTotalCalories(UInt16(min(Double(UInt16.max), round(lapKcal))))
                }
            }
            if !lapPoints.isEmpty {
                let pwrSamples = lapPoints.compactMap { $0.power }
                if !pwrSamples.isEmpty {
                    let avgPower = pwrSamples.reduce(0, +) / pwrSamples.count
                    let maxPower = pwrSamples.max() ?? 0
                    try? lapMesg.setAvgPower(UInt16(max(0, min(65535, avgPower))))
                    try? lapMesg.setMaxPower(UInt16(max(0, min(65535, maxPower))))
                    if pwrSamples.count >= 30, let lapNP = PowerMath.calculateNP(fromSamples: pwrSamples.map(Double.init)) {
                        try? lapMesg.setNormalizedPower(UInt16(max(0, min(65535, Int(round(lapNP))))))
                    }
                }
                
                let lrSamples = lapPoints.compactMap { $0.powerBalance }
                if !lrSamples.isEmpty {
                    let avgLeft = lrSamples.reduce(0, +) / Double(lrSamples.count)
                    let avgRight = 100.0 - avgLeft
                    // LeftRightBalance100 uses scale 100 and bit 15 (0x8000) for Right
                    let fitAvgLRValue = UInt16(max(0, min(round(avgRight * 100.0), 10000))) | 0x8000
                    try? lapMesg.setLeftRightBalance(LeftRightBalance100(fitAvgLRValue))
                }
                
                let hrSamples = lapPoints.compactMap { $0.hr }
                if !hrSamples.isEmpty {
                    let avgHR = hrSamples.reduce(0, +) / hrSamples.count
                    let maxHR = hrSamples.max() ?? 0
                    try? lapMesg.setAvgHeartRate(UInt8(max(0, min(255, avgHR))))
                    try? lapMesg.setMaxHeartRate(UInt8(max(0, min(255, maxHR))))
                }
                
                let cadSamples = lapPoints.compactMap { $0.cadence }
                if !cadSamples.isEmpty {
                    let avgCad = cadSamples.reduce(0, +) / cadSamples.count
                    let maxCad = cadSamples.max() ?? 0
                    try? lapMesg.setAvgCadence(UInt8(max(0, min(255, avgCad))))
                    try? lapMesg.setMaxCadence(UInt8(max(0, min(255, maxCad))))
                }
                
                let lapSpeeds = lapIndices.map { speeds[$0] }
                if !lapSpeeds.isEmpty {
                    try? lapMesg.setAvgSpeed(Float64(lapSpeeds.reduce(0, +) / Double(lapSpeeds.count)))
                    try? lapMesg.setMaxSpeed(Float64(lapSpeeds.max() ?? 0))
                }
            }
            encoder.write(mesg: lapMesg)
        }
        
        // 8. Session (Main Activity container)
        let session = SessionMesg()
        let lapActiveSum = laps.reduce(0.0) { $0 + max(0, $1.duration) }
        let resolvedTimerTime = lapActiveSum > 0 ? lapActiveSum : (activeTimerDuration > 0 ? activeTimerDuration : Double(trackpoints.count))
        try? session.setTimestamp(DateTime(date: endTime))
        try? session.setStartTime(DateTime(date: startTime))
        try? session.setTotalElapsedTime(Float64(max(0, endTime.timeIntervalSince(startTime))))
        try? session.setTotalTimerTime(Float64(resolvedTimerTime))
        try? session.setTotalDistance(Float64(totalDistance))
        if totalWorkJoules > 0 {
            try? session.setTotalWork(UInt32(min(Double(UInt32.max), round(totalWorkJoules))))
            let sessionKcal = totalWorkJoules / 1000.0
            try? session.setTotalCalories(UInt16(min(Double(UInt16.max), round(sessionKcal))))
        }
        if userFTP > 0 {
            try? session.setThresholdPower(UInt16(max(0, min(65535, Int(round(userFTP))))))
        }
        try? session.setSport(Sport.cycling)
        try? session.setSubSport(SubSport.indoorCycling)
        try? session.setFirstLapIndex(0)
        try? session.setNumLaps(UInt16(min(laps.count, Int(UInt16.max))))
        
        if !speeds.isEmpty {
            try? session.setAvgSpeed(Float64(speeds.reduce(0, +) / Double(speeds.count)))
            try? session.setMaxSpeed(Float64(speeds.max() ?? 0))
        }
        
        let pwrSamples = trackpoints.compactMap { $0.power }
        if !pwrSamples.isEmpty {
            try? session.setAvgPower(UInt16(max(0, min(65535, pwrSamples.reduce(0, +) / pwrSamples.count))))
            try? session.setMaxPower(UInt16(max(0, min(65535, pwrSamples.max() ?? 0))))
            if pwrSamples.count >= 30, let sessionNP = PowerMath.calculateNP(fromSamples: pwrSamples.map(Double.init)) {
                try? session.setNormalizedPower(UInt16(max(0, min(65535, Int(round(sessionNP))))))
                if userFTP > 0 {
                    let ifValue = PowerMath.calculateIF(np: sessionNP, ftp: userFTP)
                    let tssValue = PowerMath.calculateTSS(durationSeconds: resolvedTimerTime, np: sessionNP, ifValue: ifValue, ftp: userFTP)
                    try? session.setIntensityFactor(Float64(ifValue))
                    try? session.setTrainingStressScore(Float64(tssValue))
                }
            }
        }
        
        let hrSamples = trackpoints.compactMap { $0.hr }
        if !hrSamples.isEmpty {
            let avgHR = hrSamples.reduce(0, +) / hrSamples.count
            let maxHR = hrSamples.max() ?? 0
            try? session.setAvgHeartRate(UInt8(max(0, min(255, avgHR))))
            try? session.setMaxHeartRate(UInt8(max(0, min(255, maxHR))))
        }
        
        let cadSamples = trackpoints.compactMap { $0.cadence }
        if !cadSamples.isEmpty {
            let avgCad = cadSamples.reduce(0, +) / cadSamples.count
            let maxCad = cadSamples.max() ?? 0
            try? session.setAvgCadence(UInt8(max(0, min(255, avgCad))))
            try? session.setMaxCadence(UInt8(max(0, min(255, maxCad))))
        }
        
        let lrSamples = trackpoints.compactMap { $0.powerBalance }
        if !lrSamples.isEmpty {
            let avgLeft = lrSamples.reduce(0, +) / Double(lrSamples.count)
            let avgRight = 100.0 - avgLeft
            // LeftRightBalance100 uses scale 100 and bit 15 (0x8000) for Right
            let fitAvgLRValue = UInt16(max(0, min(round(avgRight * 100.0), 10000))) | 0x8000
            try? session.setLeftRightBalance(LeftRightBalance100(fitAvgLRValue))
        }
        
        encoder.write(mesg: session)
        
        // 9. Activity (Footer)
        let activity = ActivityMesg()
        try? activity.setTimestamp(DateTime(date: endTime))
        try? activity.setNumSessions(1)
        try? activity.setType(.manual)
        try? activity.setEvent(.activity)
        try? activity.setEventType(.stop)
        encoder.write(mesg: activity)
        
        return encoder.close()
    }
    
    private func mapIntensity(_ type: WorkoutStepType) -> Intensity {
        switch type {
        case .warmup: return .warmup
        case .work: return .active
        case .recovery: return .recovery
        case .cooldown: return .cooldown
        }
    }
}
