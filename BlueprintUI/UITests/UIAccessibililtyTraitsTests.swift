import UIKit
import XCTest
@testable import BlueprintUI


class UIAccessibilityTraits_Tests: XCTestCase {

    func test_backButton() throws {
        let root = UIViewController()
        let second = UIViewController()
        let navigationController = UINavigationController()
        navigationController.viewControllers = [root, second]

        show(vc: navigationController) { _ in

            let button = navigationController.navigationBar.findSubview(ofType: UIControl.self)

            /// The `.backButton` trait is private, so this test is here to verify it does not change.

            XCTAssertEqual(button!.accessibilityTraits, .backButton)
        }
    }

    func test_toggleSwitch() {
        let uiSwitch = UISwitch()
        let traits = UIAccessibilityTraits(with: [.toggleButton])
        XCTAssertEqual(traits, .toggleButton)
        XCTAssertTrue(uiSwitch.accessibilityTraits.contains(traits))
    }
}
