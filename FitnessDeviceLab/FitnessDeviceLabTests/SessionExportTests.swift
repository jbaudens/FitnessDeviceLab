import Testing
import Foundation
@testable import FitnessDeviceLab

@Suite("Session Export Catalog & Garmin Import")
struct SessionExportTests {
    
    @Test func catalogClassifiesDeduplicatesAndSortsFitBeforeTcxAndSetABeforeSetB() {
        let dir = URL(fileURLWithPath: "/tmp/FitnessDeviceLabExports", isDirectory: true)
        let urls = [
            dir.appendingPathComponent("Threshold_Kickr_HRM_SetB_2026-12-17T10-00-00.tcx"),
            dir.appendingPathComponent("Threshold_Kickr_HRM_SetA_2026-12-17T10-00-00.tcx"),
            dir.appendingPathComponent("notes.csv"),
            dir.appendingPathComponent("Threshold_Assioma_HRM_SetB_2026-12-17T10-00-00.fit"),
            dir.appendingPathComponent("Threshold_Kickr_HRM_SetA_2026-12-17T10-00-00.FIT"),
            dir.appendingPathComponent("./Threshold_Kickr_HRM_SetA_2026-12-17T10-00-00.FIT") // duplicate
        ]
        
        let catalog = SessionExportFile.catalog(from: urls)
        
        #expect(catalog.count == 5)
        #expect(catalog.map(\.shortLabel) == [
            "Set A .FIT",
            "Set B .FIT",
            "Set A .TCX",
            "Set B .TCX",
            ".CSV"
        ])
        
        let preferred = SessionExportFile.preferredGarminFile(from: catalog)
        #expect(preferred?.shortLabel == "Set A .FIT")
    }
    
    @Test func setTagDetectionDoesNotFalseMatchSubstrings() {
        let resetRide = SessionExportFile(url: URL(fileURLWithPath: "/tmp/ResetAll_2026-12-17.fit"))
        let sunsetRide = SessionExportFile(url: URL(fileURLWithPath: "/tmp/SunsetBeach_2026-12-17.tcx"))
        let singleFit = SessionExportFile(url: URL(fileURLWithPath: "/tmp/Endurance_2026-12-17.fit"))
        
        #expect(resetRide.setTag == nil)
        #expect(sunsetRide.setTag == nil)
        #expect(singleFit.shortLabel == ".FIT")
        #expect(sunsetRide.shortLabel == ".TCX")
    }
    
    @Test func preferredGarminFileFallsBackToTcxAndIgnoresUnsupportedFormats() {
        let tcxOnly = SessionExportFile.catalog(from: [
            URL(fileURLWithPath: "/tmp/ride.tcx"),
            URL(fileURLWithPath: "/tmp/ride.csv")
        ])
        #expect(SessionExportFile.preferredGarminFile(from: tcxOnly)?.format == .tcx)
        
        let unsupportedOnly = SessionExportFile.catalog(from: [
            URL(fileURLWithPath: "/tmp/ride.csv")
        ])
        #expect(SessionExportFile.preferredGarminFile(from: unsupportedOnly) == nil)
        #expect(SessionExportFile.preferredGarminFile(from: []) == nil)
    }
    
    @Test func garminImportURLPointsToOfficialImportEndpoint() {
        #expect(SessionExportFile.garminImportURL.absoluteString == "https://connect.garmin.com/modern/import-data")
    }
}
