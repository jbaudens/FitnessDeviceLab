import Foundation
#if canImport(HealthKit)
import HealthKit
#endif

/// Outcome of an optional Apple HealthKit workout export.
nonisolated public enum HealthKitExportResult: Equatable, Sendable {
    case saved
    case unavailable(String)
    case failed(String)
}

/// Protocol abstracting Apple HealthKit workout export for testability and multiplatform support.
@MainActor
public protocol HealthKitExporting: AnyObject {
    var isAvailable: Bool { get }
    func saveCyclingWorkout(
        startDate: Date,
        endDate: Date,
        durationSeconds: TimeInterval,
        distanceMeters: Double?,
        totalWorkKJ: Double?,
        trackpoints: [Trackpoint]
    ) async -> HealthKitExportResult
}

/// Opt-in Apple HealthKit indoor cycling exporter backed by `HKWorkoutBuilder`.
@MainActor
public final class HealthKitManager: HealthKitExporting {
    public static let shared = HealthKitManager()
    
    #if canImport(HealthKit) && !os(macOS)
    private let healthStore = HKHealthStore()
    #endif
    
    public init() {}
    
    public var isAvailable: Bool {
        #if canImport(HealthKit) && !os(macOS)
        return HKHealthStore.isHealthDataAvailable()
        #else
        return false
        #endif
    }
    
    public func saveCyclingWorkout(
        startDate: Date,
        endDate: Date,
        durationSeconds: TimeInterval,
        distanceMeters: Double?,
        totalWorkKJ: Double?,
        trackpoints: [Trackpoint]
    ) async -> HealthKitExportResult {
        #if canImport(HealthKit) && !os(macOS)
        guard HKHealthStore.isHealthDataAvailable() else {
            return .unavailable("Apple Health is not available on this device.")
        }
        
        var typesToShare: Set<HKSampleType> = [HKObjectType.workoutType()]
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { typesToShare.insert(energy) }
        if let distance = HKObjectType.quantityType(forIdentifier: .distanceCycling) { typesToShare.insert(distance) }
        if let hr = HKObjectType.quantityType(forIdentifier: .heartRate) { typesToShare.insert(hr) }
        if #available(iOS 17.0, *), let power = HKObjectType.quantityType(forIdentifier: .cyclingPower) {
            typesToShare.insert(power)
        }
        
        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: [])
            
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .cycling
            configuration.locationType = .indoor
            
            let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: configuration, device: .local())
            try await builder.beginCollection(at: startDate)
            
            var samples: [HKSample] = []
            
            if let kJ = totalWorkKJ, kJ > 0,
               let energyType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) {
                let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: kJ)
                samples.append(HKCumulativeQuantitySample(type: energyType, quantity: quantity, start: startDate, end: endDate))
            }
            
            if let dist = distanceMeters, dist > 0,
               let distType = HKObjectType.quantityType(forIdentifier: .distanceCycling) {
                let quantity = HKQuantity(unit: .meter(), doubleValue: dist)
                samples.append(HKCumulativeQuantitySample(type: distType, quantity: quantity, start: startDate, end: endDate))
            }
            
            // Downsample dense 1Hz samples to <= 600 points for fast HealthKit ingestion
            let strideStep = max(1, trackpoints.count / 600)
            let hrType = HKObjectType.quantityType(forIdentifier: .heartRate)
            let bpmUnit = HKUnit.count().unitDivided(by: .minute())
            
            for idx in Swift.stride(from: 0, to: trackpoints.count, by: strideStep) {
                let pt = trackpoints[idx]
                let sampleEnd = pt.time.addingTimeInterval(Double(strideStep))
                if let hr = pt.hr, hr > 0, let hrType {
                    let q = HKQuantity(unit: bpmUnit, doubleValue: Double(hr))
                    samples.append(HKQuantitySample(type: hrType, quantity: q, start: pt.time, end: sampleEnd))
                }
                if #available(iOS 17.0, *),
                   let watts = pt.power, watts >= 0,
                   let pwrType = HKObjectType.quantityType(forIdentifier: .cyclingPower) {
                    let q = HKQuantity(unit: .watt(), doubleValue: Double(watts))
                    samples.append(HKQuantitySample(type: pwrType, quantity: q, start: pt.time, end: sampleEnd))
                }
            }
            
            if !samples.isEmpty {
                try await builder.addSamples(samples)
            }
            
            try await builder.endCollection(at: endDate)
            _ = try await builder.finishWorkout()
            return .saved
        } catch {
            return .failed(error.localizedDescription)
        }
        #else
        return .unavailable("Apple Health export is available on iOS.")
        #endif
    }
}
