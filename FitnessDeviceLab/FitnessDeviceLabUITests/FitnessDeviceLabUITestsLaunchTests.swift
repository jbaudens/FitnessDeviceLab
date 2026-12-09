import XCTest

final class FitnessDeviceLabUITestsLaunchTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        false
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchDisplaysDevicesScreen() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetState"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Devices"].waitForExistence(timeout: 5), "App should launch directly onto the Devices screen")

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Launch Screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
