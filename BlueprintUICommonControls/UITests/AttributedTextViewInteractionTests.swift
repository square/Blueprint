import XCTest

final class AttributedTextViewInteractionTests: XCTestCase {
    func test_multipleLinksActivateWithoutSelectionAndUseReplacementHandler() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        app.launchArguments = ["-attributed-text-view", "-label-role"]
        app.launch()
        for title in ["Terms", "Privacy"] {
            let link = app.links[title]
            XCTAssertTrue(link.waitForExistence(timeout: 5))
            link.tap()
            XCTAssertEqual(app.staticTexts["result"].label, "Handler 1: https://example.com/" + title.lowercased())
        }
        app.buttons["Replace handler"].tap()
        app.links["Terms"].tap()
        XCTAssertEqual(app.staticTexts["result"].label, "Handler 2: https://example.com/terms")
    }

    func test_linkMenuKeepsSystemActionsWithCustomHandler() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        app.launchArguments = ["-attributed-text-view"]
        app.launch()
        let link = app.links["Terms"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        link.press(forDuration: 1.1)

        XCTAssertTrue(app.buttons["Open Link"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Copy Link"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Share")).firstMatch.exists)
    }

    func test_combinedSingleLinkRetainsTouchInteractionWithHeader() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        for extra in [[], ["-heading"]] {
            app.launchArguments = ["-attributed-text-view", "-single-link", "-label-role", "-combine"] + extra
            app.launch()
            let link = app.descendants(matching: .any)["composed"]
            XCTAssertTrue(link.waitForExistence(timeout: 5))
            link.tap()
            XCTAssertEqual(app.staticTexts["result"].label, "Handler 1: https://example.com/terms")
        }
    }

    func test_combinedLinkAccessibilityActivationMatchesUIKitWithHeader() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        for heading in [false, true] {
            var outcomes: [String] = []
            for reference in [true, false] {
                app.launchArguments = ["-attributed-text-view", "-single-link", "-label-role", "-combine"]
                    + (heading ? ["-heading"] : []) + (reference ? ["-uikit-reference"] : [])
                app.launch()
                let link = app.descendants(matching: .any)["composed"]
                XCTAssertTrue(link.waitForExistence(timeout: 5))
                app.buttons["Activate accessibility"].tap()
                let result = app.staticTexts["result"]
                XCTAssertNotEqual(result.label, "Ready")
                outcomes.append(result.label)
                if result.label.hasPrefix("Native fallback") {
                    XCTAssertEqual(result.label, "Native fallback; link=true; header=\(heading)")
                    link.tap()
                    XCTAssertEqual(
                        result.label,
                        "Handler 1: https://example.com/terms",
                        "Reference: \(reference), heading: \(heading)"
                    )
                } else {
                    XCTAssertEqual(result.label, "Handler 1: https://example.com/terms")
                }
            }
            // A false native result leaves activation to UIKit's fallback; touch is tested separately.
            XCTAssertEqual(outcomes[0], outcomes[1], "Heading: \(heading)")
        }
    }

    func test_combinedTextUsesItsRoleAndPreservesExplicitValues() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        let cases: [(arguments: [String], label: String, value: String, hint: String?)] = [
            (["-label-role"], "Terms Privacy", "", nil),
            ([], "", "Terms Privacy", nil),
            (["-value-role"], "", "Terms Privacy", nil),
            (["-hint-role"], "", "", "Terms Privacy"),
            (["-label-role", "-explicit-value"], "Terms Privacy", "42 dollars", nil),
            (["-label-role", "-single-link"], "Terms", "", nil),
        ]
        for (arguments, label, value, hint) in cases {
            app.launchArguments = ["-attributed-text-view", "-combine"] + arguments
            app.launch()
            let combined = app.descendants(matching: .any)["composed"]
            XCTAssertTrue(combined.waitForExistence(timeout: 5))
            XCTAssertEqual(combined.label, label)
            XCTAssertEqual(combined.value as? String ?? "", value)
            if let hint {
                app.buttons["Read accessibility hint"].tap()
                XCTAssertEqual(app.staticTexts["result"].label, hint)
            }
        }
    }

    func test_customContainerKeepsLinkedLabelAndItsOwnValue() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        app.launchArguments = ["-attributed-text-view", "-label-role", "-custom-container"]
        app.launch()

        let combined = app.descendants(matching: .any)["composed"]
        XCTAssertTrue(combined.waitForExistence(timeout: 5))
        XCTAssertEqual(combined.label, "Terms Privacy")
        XCTAssertEqual(combined.value as? String, "42 dollars")
    }

    func test_displayListKeepsSeparateItemsAndPassesTapsToParent() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        for role in [[], ["-label-role"]] {
            app.launchArguments = ["-attributed-text-view", "-native-list", "-tap-parent"] + role
            app.launch()
            for item in ["First item", "Second item", "Third item"] {
                XCTAssertTrue(app.staticTexts[item].waitForExistence(timeout: 5))
            }
            app.staticTexts["First item"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertEqual(app.staticTexts["result"].label, "Parent tapped")
        }
    }

    func test_detectedLinksActivateWithoutSelectionAndCanBeDisabled() {
        let app = XCUIApplication(bundleIdentifier: "com.squareup.blueprint.BlueprintUICommonControlsTestHost")
        for (arguments, fragment) in [([], "/detected"), (["-detect-dates"], "2030")] {
            app.launchArguments = ["-attributed-text-view", "-detect-links"] + arguments
            app.launch()
            let detected = app.links.matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
            XCTAssertTrue(detected.waitForExistence(timeout: 5))
            detected.tap()
            let result = app.staticTexts["result"].label
            if arguments.isEmpty {
                XCTAssertEqual(result, "Handler 1: https://example.com/detected")
            } else {
                XCTAssertTrue(result.hasPrefix("Handler 1: calshow:"))
            }
            app.buttons["Disable detection"].tap()
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: detected)
            XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
            XCTAssertTrue(app.links["Terms"].exists)
        }
    }
}
