import XCTest

final class FitnessDeviceLabUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    @MainActor
    func testUserWalkthrough() throws {
        // 1. Devices Tab (Initial screen)
        // Add virtual sensors to simulate a user setup
        let addVirtual = app.buttons["add_virtual_device"]
        if addVirtual.waitForExistence(timeout: 5) {
            addVirtual.tap()
            addVirtual.tap()
        }
        
        // Connect the virtual devices
        let connectButton1 = app.buttons["connect_button_virtual_trainer_1"]
        if connectButton1.waitForExistence(timeout: 5) {
            connectButton1.tap()
        }
        
        let connectButton2 = app.buttons["connect_button_virtual_trainer_2"]
        if connectButton2.waitForExistence(timeout: 5) {
            connectButton2.tap()
        }
        
        takeScreenshot(name: "1_Devices_Tab")

        // 2. Library Tab
        navigateToTab(name: "Library", identifier: "tab_library")
        takeScreenshot(name: "2_Library_Tab")

        // 3. Workout Tab (Setup)
        navigateToTab(name: "Workout", identifier: "tab_workout")

        // Wait for setup screen
        XCTAssertTrue(app.staticTexts["Workout Setup"].waitForExistence(timeout: 5))
        takeScreenshot(name: "3_Workout_Setup_Initial")

        // Try to select sensors for SET A
        let hrPickerA = app.buttons["hr_picker_a"]
        if hrPickerA.waitForExistence(timeout: 5) {
            hrPickerA.tap()
            let virtual1 = app.buttons["Virtual Trainer 1"]
            if virtual1.waitForExistence(timeout: 2) {
                virtual1.tap()
            }
        }

        let pwrPickerA = app.buttons["pwr_picker_a"]
        if pwrPickerA.waitForExistence(timeout: 5) {
            pwrPickerA.tap()
            let virtual1 = app.buttons["Virtual Trainer 1"]
            if virtual1.waitForExistence(timeout: 2) {
                virtual1.tap()
            }
        }

        // Try to select sensors for SET B
        let hrPickerB = app.buttons["hr_picker_b"]
        if hrPickerB.waitForExistence(timeout: 5) {
            if !hrPickerB.isHittable {
                app.swipeUp()
            }
            hrPickerB.tap()
            let virtual2 = app.buttons["Virtual Trainer 2"]
            if virtual2.waitForExistence(timeout: 2) {
                virtual2.tap()
            }
        }

        let pwrPickerB = app.buttons["pwr_picker_b"]
        if pwrPickerB.waitForExistence(timeout: 5) {
            if !pwrPickerB.isHittable {
                app.swipeUp()
            }
            pwrPickerB.tap()
            let virtual2 = app.buttons["Virtual Trainer 2"]
            if virtual2.waitForExistence(timeout: 2) {
                virtual2.tap()
            }
        }
        takeScreenshot(name: "3_Workout_Setup_Configured")

        // 4. Start Workout (Active Lab Mode)
        let startButton = app.buttons["Start Free Ride"]
        if startButton.waitForExistence(timeout: 5) {
            startButton.tap()
        }        
        // Wait for workout to start and dashboard to load
        XCTAssertTrue(app.staticTexts["SET A"].waitForExistence(timeout: 5))
        
        // Wait a bit for charts to populate
        sleep(2)
        takeScreenshot(name: "4_Active_Workout_LabMode")
        
        // 5. Settings Tab
        navigateToTab(name: "Settings", identifier: "tab_settings")
        takeScreenshot(name: "5_Settings_Tab")
    }

    @MainActor
    private func navigateToTab(name: String, identifier: String) {
        let namedButton = app.buttons[name]
        let identifiedElement = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        let namedText = app.staticTexts[name].firstMatch

        if namedButton.exists && namedButton.isHittable {
            namedButton.tap()
            return
        }
        if identifiedElement.exists && identifiedElement.isHittable {
            identifiedElement.tap()
            return
        }

        // Reveal hidden NavigationSplitView sidebar on iPad/Mac
        let sidebarToggleCandidates = [
            app.buttons["ToggleSidebar"],
            app.buttons["Show Sidebar"],
            app.buttons["Sidebar"],
            app.buttons["Lab Dashboard"],
            app.navigationBars.buttons.element(boundBy: 0)
        ]
        for candidate in sidebarToggleCandidates {
            if candidate.exists && candidate.isHittable {
                candidate.tap()
                break
            }
        }

        if identifiedElement.waitForExistence(timeout: 3) && identifiedElement.isHittable {
            identifiedElement.tap()
        } else if namedButton.waitForExistence(timeout: 2) && namedButton.isHittable {
            namedButton.tap()
        } else if namedText.waitForExistence(timeout: 2) {
            namedText.tap()
        } else {
            XCTFail("Could not find \(name) tab")
        }
    }

    private func takeScreenshot(name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
