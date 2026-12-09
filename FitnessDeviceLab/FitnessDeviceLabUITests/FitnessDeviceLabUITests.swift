import XCTest

final class FitnessDeviceLabUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launchApp(seedVirtualDevices: Bool = false) {
        var args = ["-UITesting", "-ResetState"]
        if seedVirtualDevices {
            args.append("-SeedVirtualDevices")
        }
        app.launchArguments = args
        app.launch()
    }

    // MARK: - 1. Devices Setup -> Active Free Ride -> Record/Lap/Pause/Stop -> Summary -> Compare -> Discard

    @MainActor
    func testDevicesSetupAndFreeRideSessionLifecycle() throws {
        launchApp(seedVirtualDevices: false)

        // 1. Add and connect two virtual trainers on the Devices tab
        let addVirtual = app.buttons["add_virtual_device"]
        XCTAssertTrue(addVirtual.waitForExistence(timeout: 5), "Add Virtual button should exist on Devices tab")
        addVirtual.tap()
        addVirtual.tap()

        let connectButton1 = app.buttons["connect_button_virtual_trainer_1"]
        XCTAssertTrue(connectButton1.waitForExistence(timeout: 5), "Connect button for Virtual Trainer 1 should exist")
        connectButton1.tap()

        let connectButton2 = app.buttons["connect_button_virtual_trainer_2"]
        XCTAssertTrue(connectButton2.waitForExistence(timeout: 5), "Connect button for Virtual Trainer 2 should exist")
        connectButton2.tap()

        takeScreenshot(name: "1_Devices_Tab")

        // 2. Navigate to Workout Setup and assign Set A & Set B sensors
        navigateToTab(name: "Workout", identifier: "tab_workout")
        XCTAssertTrue(app.staticTexts["workout_setup_header"].waitForExistence(timeout: 5), "Workout Setup header should appear")

        selectSensor(pickerID: "hr_picker_a", optionName: "Virtual Trainer 1")
        selectSensor(pickerID: "pwr_picker_a", optionName: "Virtual Trainer 1")
        selectSensor(pickerID: "hr_picker_b", optionName: "Virtual Trainer 2")
        selectSensor(pickerID: "pwr_picker_b", optionName: "Virtual Trainer 2")
        takeScreenshot(name: "2_Workout_Setup_Configured")

        // 3. Load Free Ride session
        let startSessionButton = app.buttons["start_session_button"]
        scrollUntilVisible(startSessionButton)
        XCTAssertTrue(startSessionButton.waitForExistence(timeout: 5), "Start Free Ride button should exist")
        XCTAssertTrue(startSessionButton.isEnabled, "Start Free Ride should be enabled once sensors are selected")
        startSessionButton.tap()

        XCTAssertTrue(app.staticTexts["SET A"].waitForExistence(timeout: 5), "Active dashboard should display SET A")

        // 4. Start Recording, trigger a manual lap, pause & resume, then Stop & Save
        let startRecording = app.buttons["cockpit_start_recording_button"]
        XCTAssertTrue(startRecording.waitForExistence(timeout: 5), "Cockpit START button should appear")
        startRecording.tap()

        let lapButton = app.buttons["cockpit_lap_button"]
        XCTAssertTrue(lapButton.waitForExistence(timeout: 5), "Lap button should appear once recording")

        // Wait until at least one recorded tick updates the lap label or timer before lapping
        let lapLabel = app.staticTexts["cockpit_lap_label"]
        XCTAssertTrue(lapLabel.waitForExistence(timeout: 5))
        XCTAssertEqual(lapLabel.label, "LAP 1")

        // Wait briefly for deterministic virtual sensor samples to be recorded on both recorders
        let lap2Expectation = expectation(description: "Wait for recording ticks")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            lap2Expectation.fulfill()
        }
        wait(for: [lap2Expectation], timeout: 4.0)

        lapButton.tap()
        let lap2Predicate = NSPredicate(format: "label == 'LAP 2'")
        expectation(for: lap2Predicate, evaluatedWith: lapLabel)
        waitForExpectations(timeout: 5)

        // Pause and resume
        let pauseResumeButton = app.buttons["cockpit_pause_resume_button"]
        XCTAssertTrue(pauseResumeButton.exists)
        pauseResumeButton.tap()
        XCTAssertFalse(lapButton.isEnabled, "Lap button should be disabled while paused")
        pauseResumeButton.tap()
        XCTAssertTrue(lapButton.isEnabled, "Lap button should re-enable after resume")
        takeScreenshot(name: "3_Active_Workout_Recording")

        // Stop & Save
        let stopButton = app.buttons["cockpit_stop_button"]
        XCTAssertTrue(stopButton.exists)
        stopButton.tap()

        let confirmStop = app.buttons["Stop & Save"]
        XCTAssertTrue(confirmStop.waitForExistence(timeout: 5), "Stop confirmation alert should appear")
        confirmStop.tap()

        // 5. Verify Session Summary, Dual Power Comparison sheet, and Discard flow
        let summaryCard = app.descendants(matching: .any).matching(identifier: "session_summary_card").firstMatch
        XCTAssertTrue(summaryCard.waitForExistence(timeout: 10), "Session Summary card should appear after saving")
        takeScreenshot(name: "4_Session_Summary")

        let compareButton = app.buttons["compare_sensors_button"]
        XCTAssertTrue(compareButton.waitForExistence(timeout: 5), "Compare Sensors button should appear for dual recorders")
        compareButton.tap()

        let doneButton = app.buttons["dual_comparison_done_button"]
        XCTAssertTrue(doneButton.waitForExistence(timeout: 5), "Dual Power Lab sheet should open")
        doneButton.tap()

        let discardButton = app.buttons["discard_session_button"]
        XCTAssertTrue(discardButton.waitForExistence(timeout: 5))
        discardButton.tap()

        let confirmDiscard = app.buttons["Discard"]
        XCTAssertTrue(confirmDiscard.waitForExistence(timeout: 5))
        confirmDiscard.tap()

        XCTAssertTrue(app.staticTexts["workout_setup_header"].waitForExistence(timeout: 5), "Discarding should return to Workout Setup")
    }

    // MARK: - 2. Create & Save Workout in Editor

    @MainActor
    func testCreateAndSaveWorkoutInEditor() throws {
        launchApp(seedVirtualDevices: false)

        navigateToTab(name: "Library", identifier: "tab_library")
        let createButton = app.buttons["create_workout_button"]
        XCTAssertTrue(createButton.waitForExistence(timeout: 5), "Create Workout button should exist")
        createButton.tap()

        let saveButton = app.buttons["editor_save_button"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5), "Save button should appear in editor")
        XCTAssertFalse(saveButton.isEnabled, "Save button must be disabled before steps are added")

        // Update workout name (tap trailing edge so deletes clear the existing placeholder text)
        let nameField = app.textFields["editor_workout_name_field"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        if let existing = nameField.value as? String, !existing.isEmpty {
            let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count)
            nameField.typeText(deleteString)
        }
        nameField.typeText("UI Test Intervals")

        // Add steps via palette
        let warmupItem = app.descendants(matching: .any).matching(identifier: "palette_item_warmup").firstMatch
        scrollUntilVisible(warmupItem)
        XCTAssertTrue(warmupItem.waitForExistence(timeout: 5), "Warmup palette item should exist")
        warmupItem.tap()

        let workItem = app.descendants(matching: .any).matching(identifier: "palette_item_work").firstMatch
        XCTAssertTrue(workItem.waitForExistence(timeout: 5), "Work palette item should exist")
        workItem.tap()

        XCTAssertTrue(saveButton.isEnabled, "Save button should enable once name and steps are present")
        saveButton.tap()

        // Filter to Zone 4 (matching the 100% FTP Work step) so the new workout is immediately in view
        let z4Filter = app.buttons["zone_filter_z4"]
        XCTAssertTrue(z4Filter.waitForExistence(timeout: 5), "Library should reappear after saving")
        z4Filter.tap()

        let savedWorkout = app.staticTexts["UI Test Intervals"]
        scrollUntilVisible(savedWorkout)
        XCTAssertTrue(savedWorkout.waitForExistence(timeout: 5), "Saved workout should appear in Library")
    }

    // MARK: - 3. Library Filtering & Sorting

    @MainActor
    func testLibraryFilteringAndSorting() throws {
        launchApp(seedVirtualDevices: false)

        navigateToTab(name: "Library", identifier: "tab_library")
        let hrFilter = app.buttons["metric_filter_hr"]
        XCTAssertTrue(hrFilter.waitForExistence(timeout: 5))
        hrFilter.tap()

        let powerFilter = app.buttons["metric_filter_power"]
        XCTAssertTrue(powerFilter.waitForExistence(timeout: 5))
        powerFilter.tap()

        let allMetrics = app.buttons["metric_filter_all"]
        XCTAssertTrue(allMetrics.waitForExistence(timeout: 5))
        allMetrics.tap()

        let sortMenu = app.buttons["library_sort_menu"]
        XCTAssertTrue(sortMenu.waitForExistence(timeout: 5))
        sortMenu.tap()

        let durationOption = app.buttons["Duration"]
        XCTAssertTrue(durationOption.waitForExistence(timeout: 5))
        durationOption.tap()

        XCTAssertTrue(app.buttons["library_sort_menu"].waitForExistence(timeout: 5))
    }

    // MARK: - 4. Settings Altitude Override & Reset to Defaults

    @MainActor
    func testSettingsToggleAltitudeOverrideAndReset() throws {
        launchApp(seedVirtualDevices: false)

        navigateToTab(name: "Settings", identifier: "tab_settings")

        let overrideToggle = app.switches["settings_altitude_override_toggle"]
        scrollUntilVisible(overrideToggle)
        XCTAssertTrue(overrideToggle.waitForExistence(timeout: 5), "Manual Altitude Override toggle should exist")
        // In SwiftUI List rows, the switch element spans the row width; tap the trailing knob region
        let innerSwitch = overrideToggle.switches.firstMatch
        if innerSwitch.exists && innerSwitch.isHittable {
            innerSwitch.tap()
        } else {
            overrideToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }

        let fixedAltLabel = app.staticTexts["Fixed Alt."]
        scrollUntilVisible(fixedAltLabel, maxSwipes: 2)
        XCTAssertTrue(fixedAltLabel.waitForExistence(timeout: 5), "Fixed Alt. row should appear when override is enabled")

        let resetButton = app.buttons["settings_reset_button"]
        scrollUntilVisible(resetButton)
        XCTAssertTrue(resetButton.waitForExistence(timeout: 5), "Reset settings button should exist")
        resetButton.tap()

        let confirmReset = app.buttons["Reset to Defaults"]
        XCTAssertTrue(confirmReset.waitForExistence(timeout: 5), "Reset confirmation action should appear")
        confirmReset.tap()

        let fixedAltGone = NSPredicate(format: "exists == false")
        expectation(for: fixedAltGone, evaluatedWith: app.staticTexts["Fixed Alt."])
        waitForExpectations(timeout: 5)
    }

    // MARK: - Helpers

    @MainActor
    private func selectSensor(pickerID: String, optionName: String) {
        let picker = app.buttons[pickerID]
        scrollUntilVisible(picker)
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "Sensor picker \(pickerID) should exist")
        picker.tap()

        let option = app.buttons[optionName]
        XCTAssertTrue(option.waitForExistence(timeout: 5), "Sensor option \(optionName) should appear for \(pickerID)")
        option.tap()
    }

    @MainActor
    private func scrollUntilVisible(_ element: XCUIElement, maxSwipes: Int = 5) {
        var attempts = 0
        while (!element.exists || !element.isHittable) && attempts < maxSwipes {
            app.swipeUp()
            attempts += 1
        }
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
