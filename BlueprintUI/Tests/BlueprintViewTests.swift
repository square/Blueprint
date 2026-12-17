import XCTest
@testable import BlueprintUI

class BlueprintViewTests: XCTestCase {

    @MainActor
    func test_defaultLayoutModeChangeInvalidatesSurvivingView() {
        var measurementCount = 0
        let view = BlueprintView(element: MeasurableElement { _ in
            measurementCount += 1
            return CGSize(width: 100, height: 50)
        })
        let size = CGSize(width: 200, height: 100)

        _ = view.sizeThatFits(size)
        _ = view.sizeThatFits(size)
        XCTAssertEqual(measurementCount, 1)

        weak var releasedView: BlueprintView?
        autoreleasepool {
            let temporaryView = BlueprintView()
            releasedView = temporaryView
        }
        XCTAssertNil(releasedView)

        NotificationCenter.default.post(name: .defaultLayoutModeChanged, object: nil)

        _ = view.sizeThatFits(size)
        XCTAssertEqual(measurementCount, 2)
    }

    @MainActor
    func test_defaultLayoutModeChangePreservesExplicitLayoutModeCache() {
        var measurementCount = 0
        let view = BlueprintView(element: MeasurableElement { _ in
            measurementCount += 1
            return CGSize(width: 100, height: 50)
        })
        view.layoutMode = .caffeinated
        let size = CGSize(width: 200, height: 100)

        _ = view.sizeThatFits(size)
        XCTAssertEqual(measurementCount, 1)

        NotificationCenter.default.post(name: .defaultLayoutModeChanged, object: nil)

        _ = view.sizeThatFits(size)
        XCTAssertEqual(measurementCount, 1)
    }

    func test_sizeThatFits() {

        /// NOTE: References to `.greatestFiniteMagnitude` always refer to the fully qualified type,
        /// `CGFloat.greatestFiniteMagnitude` to ensure we are not implicitly comparing against doubles,
        /// which have a different underlying type on 32 bit devices.

        let blueprintView = BlueprintView()

        // Normal sizes.

        do {
            let element = MeasurableElement { constraint in
                XCTAssertEqual(constraint.maximum, CGSize(width: 200, height: 100))
                return CGSize(width: 100, height: 50)
            }

            blueprintView.element = element

            XCTAssertEqual(blueprintView.sizeThatFits(CGSize(width: 200, height: 100)), CGSize(width: 100, height: 50))
        }

        // Unconstrained in both axes.

        do {
            let element = MeasurableElement { constraint in
                XCTAssertEqual(constraint.width, .unconstrained)
                XCTAssertEqual(constraint.height, .unconstrained)
                XCTAssertEqual(
                    constraint.maximum,
                    CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
                )

                return CGSize(width: 100, height: 50)
            }

            blueprintView.element = element

            XCTAssertEqual(blueprintView.sizeThatFits(.zero), CGSize(width: 100, height: 50))
            XCTAssertEqual(
                blueprintView.sizeThatFits(CGSize(
                    width: CGFloat.greatestFiniteMagnitude,
                    height: CGFloat.greatestFiniteMagnitude
                )),
                CGSize(width: 100, height: 50)
            )
            XCTAssertEqual(
                blueprintView.sizeThatFits(CGSize(width: CGFloat.infinity, height: CGFloat.infinity)),
                CGSize(width: 100, height: 50)
            )
        }

        // Unconstrained in one axis only.

        do {
            // X

            do {
                let element = MeasurableElement { constraint in
                    XCTAssertEqual(constraint.width, .unconstrained)
                    XCTAssertEqual(constraint.height.maximum, 100.0)
                    XCTAssertEqual(constraint.maximum, CGSize(width: CGFloat.greatestFiniteMagnitude, height: 100.0))

                    return CGSize(width: 100, height: 50)
                }

                blueprintView.element = element

                XCTAssertEqual(
                    blueprintView.sizeThatFits(CGSize(width: 0.0, height: 100.0)),
                    CGSize(width: 100, height: 50)
                )
                XCTAssertEqual(
                    blueprintView.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 100.0)),
                    CGSize(width: 100, height: 50)
                )
                XCTAssertEqual(
                    blueprintView.sizeThatFits(CGSize(width: CGFloat.infinity, height: 100.0)),
                    CGSize(width: 100, height: 50)
                )
            }

            // Y

            do {
                let element = MeasurableElement { constraint in
                    XCTAssertEqual(constraint.width.maximum, 100.0)
                    XCTAssertEqual(constraint.height, .unconstrained)
                    XCTAssertEqual(constraint.maximum, CGSize(width: 100.0, height: CGFloat.greatestFiniteMagnitude))

                    return CGSize(width: 100, height: 50)
                }

                blueprintView.element = element

                XCTAssertEqual(
                    blueprintView.sizeThatFits(CGSize(width: 100.0, height: 0.0)),
                    CGSize(width: 100, height: 50)
                )
                XCTAssertEqual(
                    blueprintView.sizeThatFits(CGSize(width: 100.0, height: CGFloat.greatestFiniteMagnitude)),
                    CGSize(width: 100, height: 50)
                )
                XCTAssertEqual(
                    blueprintView.sizeThatFits(CGSize(width: 100.0, height: CGFloat.infinity)),
                    CGSize(width: 100, height: 50)
                )
            }
        }
    }

    func test_displaysSimpleView() {

        let blueprintView = BlueprintView(element: SimpleViewElement(color: .red))

        XCTAssert(UIView.self == type(of: blueprintView.currentNativeViewControllers[0].node.view))
        XCTAssertEqual(blueprintView.currentNativeViewControllers[0].node.view.frame, blueprintView.bounds)
    }

    func test_updatesExistingViews() {
        let blueprintView = BlueprintView(element: SimpleViewElement(color: .green))

        let initialView = blueprintView.currentNativeViewControllers[0].node.view
        XCTAssertEqual(initialView.backgroundColor, UIColor.green)

        blueprintView.element = SimpleViewElement(color: .blue)

        XCTAssert(initialView === blueprintView.currentNativeViewControllers[0].node.view)
        XCTAssertEqual(initialView.backgroundColor, UIColor.blue)
    }

    func test_viewOrder() {
        let blueprintView = BlueprintView()

        var tags: [Int]

        blueprintView.element = TestContainer(
            children: [
                TestElement1(tag: 1),
                TestElement1(tag: 2),
            ]
        )

        tags = [1, 2]
        for index in blueprintView.currentNativeViewControllers.indices {
            let node = blueprintView.currentNativeViewControllers[index].node

            let viewAtIndex = node.view.superview!.subviews[index]
            XCTAssertEqual(node.view, viewAtIndex)
            XCTAssertEqual(node.view.tag, tags[index])
        }

        blueprintView.element = TestContainer(
            children: [
                TestElement2(tag: 3),
                TestElement1(tag: 4),
            ]
        )

        tags = [3, 4]
        for index in blueprintView.currentNativeViewControllers.indices {
            let node = blueprintView.currentNativeViewControllers[index].node

            let viewAtIndex = node.view.superview!.subviews[index]
            XCTAssertEqual(node.view, viewAtIndex)
            XCTAssertEqual(node.view.tag, tags[index])
        }
    }

    func test_nil_element() {

        let view = BlueprintView()
        view.layoutIfNeeded()

        XCTAssertNil(view.element)
        XCTAssertEqual(view.needsViewHierarchyUpdate, false)

        view.element = nil
        XCTAssertEqual(view.needsViewHierarchyUpdate, false)
    }

    func test_recursiveLayout() {
        let view = BlueprintView()

        var layoutRecursed = false

        func onLayoutSubviews() {
            layoutRecursed = true
        }

        struct TestElement: Element {
            var onLayoutSubviews: () -> Void

            var content: ElementContent {
                ElementContent(intrinsicSize: .zero)
            }

            func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
                TestView.describe { config in
                    config.apply { view in
                        // make sure UIKit knows we want a chance for layout
                        view.setNeedsLayout()
                    }
                    config[\.onLayoutSubviews] = onLayoutSubviews
                }
            }

            class TestView: UIView {
                var onLayoutSubviews: (() -> Void)?

                override func layoutSubviews() {
                    super.layoutSubviews()
                    onLayoutSubviews?()
                }
            }
        }

        view.element = TestElement(onLayoutSubviews: onLayoutSubviews)

        // trigger a layout pass
        _ = view.currentNativeViewControllers

        XCTAssertTrue(layoutRecursed)
    }

    func test_safeAreaChangeDuringUpdateDefersNestedUpdate() {
        let viewController = UIViewController()
        let view = BlueprintView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

        viewController.view.frame = view.bounds
        viewController.view.addSubview(view)

        let window = UIWindow(frame: view.bounds)
        window.rootViewController = viewController
        window.makeKeyAndVisible()

        let safeAreaInvalidation = SafeAreaInvalidation()

        struct SafeAreaInvalidatingElement: Element {
            weak var viewController: UIViewController?
            let safeAreaInvalidation: SafeAreaInvalidation

            var content: ElementContent {
                ElementContent(measuring: Spacer(width: 1, height: 1))
            }

            func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
                SafeAreaInvalidatingView.describe { config in
                    config.builder = {
                        SafeAreaInvalidatingView(
                            frame: context.bounds,
                            viewController: viewController,
                            safeAreaInvalidation: safeAreaInvalidation
                        )
                    }

                    config.apply { view in
                        view.viewController = viewController
                        view.safeAreaInvalidation = safeAreaInvalidation
                    }
                }
            }
        }

        final class SafeAreaInvalidation {
            var hasInvalidatedSafeArea = false
        }

        final class SafeAreaInvalidatingView: UIView {
            weak var viewController: UIViewController?
            var safeAreaInvalidation: SafeAreaInvalidation

            init(
                frame: CGRect,
                viewController: UIViewController?,
                safeAreaInvalidation: SafeAreaInvalidation
            ) {
                self.viewController = viewController
                self.safeAreaInvalidation = safeAreaInvalidation
                super.init(frame: frame)
            }

            required init?(coder: NSCoder) { fatalError() }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                invalidateSafeAreaOnce()
            }

            override func layoutSubviews() {
                super.layoutSubviews()
                invalidateSafeAreaOnce()
            }

            private func invalidateSafeAreaOnce() {
                guard
                    safeAreaInvalidation.hasInvalidatedSafeArea == false,
                    window != nil,
                    let viewController
                else {
                    return
                }

                safeAreaInvalidation.hasInvalidatedSafeArea = true

                viewController.additionalSafeAreaInsets.bottom += 1
                viewController.view.setNeedsLayout()
                viewController.view.layoutIfNeeded()
            }
        }

        view.element = SafeAreaInvalidatingElement(
            viewController: viewController,
            safeAreaInvalidation: safeAreaInvalidation
        )
        view.layoutIfNeeded()
    }

    func test_elementChangeAndForcedLayoutDuringUpdateDefersNestedUpdate() {
        let view = BlueprintView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        var didTriggerReentrantUpdate = false

        // Mirrors the navigation-bar crash shape: while the view is mid-update, a view
        // callback replaces `element` and forces a synchronous layout pass.
        view.element = CallbackElement {
            guard !didTriggerReentrantUpdate else { return }
            didTriggerReentrantUpdate = true

            view.element = IdentifiedElement(identifier: "replacement")
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }

        view.layoutIfNeeded()

        XCTAssertTrue(didTriggerReentrantUpdate)

        // The deferred update applies the replacement element on a following
        // main run loop turn.
        let deadline = Date(timeIntervalSinceNow: 5)

        while findView(withAccessibilityIdentifier: "replacement", in: view) == nil, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            view.layoutIfNeeded()
        }

        XCTAssertNotNil(findView(withAccessibilityIdentifier: "replacement", in: view))
    }

    private func findView(withAccessibilityIdentifier identifier: String, in root: UIView) -> UIView? {
        if root.accessibilityIdentifier == identifier {
            return root
        }

        for subview in root.subviews {
            if let match = findView(withAccessibilityIdentifier: identifier, in: subview) {
                return match
            }
        }

        return nil
    }

    func test_baseEnvironment() {
        enum TestValue {
            case defaultValue
            case right
        }

        struct TestKey: EnvironmentKey {
            static var defaultValue: TestValue = .defaultValue
        }

        let view = BlueprintView()

        var environment = Environment.empty
        environment[TestKey.self] = .right
        view.environment = environment

        var value: TestValue = .defaultValue

        func updateValue(new: TestValue) {
            value = new
        }

        struct TestElement: Element {
            var updateValue: (TestValue) -> Void

            var content: ElementContent {
                ElementContent(intrinsicSize: .zero)
            }

            func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
                updateValue(context.environment[TestKey.self])
                return nil
            }
        }

        view.element = TestElement(updateValue: updateValue)

        // trigger a layout pass
        _ = view.currentNativeViewControllers

        XCTAssertEqual(value, .right)
    }

    func test_inheritedEnvironment_propagation() {

        /// This test sets up a nested element structure which contains nested Blueprint views;
        /// which have their own element hierarchies that they manage. By setting up this
        /// configuration, we check to see if `Environment` propagation works properly
        /// through multiple layers of nested blueprint views and environment customization.
        ///
        /// The final view and element structure we will have is:
        ///
        /// ```
        /// BlueprintView()
        ///     AdaptedEnvironment("root element")
        ///         TestElement(view: nil)
        ///             TestElement(view: view1)
        ///                 ViewWrappingBlueprintView()
        ///                     ---- End of Managed Blueprint Views ----
        ///
        ///                      BlueprintView()
        ///                          EnvironmentReader()
        ///                             AdaptedEnvironment("inner blueprint view")
        ///                                 TestElement(view: view2)
        ///                                     ViewWrappingBlueprintView()
        ///                                         ---- End of Managed Blueprint Views ----
        ///
        ///                                         BlueprintView()
        ///                                             EnvironmentReader()
        ///                                                 Empty()
        /// ```

        let view = BlueprintView()

        var readEnvironment1: Environment = .empty
        var readEnvironment2: Environment = .empty

        let view1 = ViewWrappingBlueprintView(frame: .zero)
        let view2 = ViewWrappingBlueprintView(frame: .zero)

        view1.blueprintView.element = EnvironmentReader { env in
            readEnvironment1 = env

            return TestElement(
                view: { view2 },
                child: nil
            )
            .adaptedEnvironment(key: InnerBlueprintViewKey.self, value: "inner blueprint view")
        }

        view2.blueprintView.element = EnvironmentReader { env in
            readEnvironment2 = env

            return Empty()
        }

        view.environment[ViewKey.self] = "view level environment"

        view.element = TestElement(
            view: nil,
            child: TestElement(
                view: { view1 },
                child: nil
            )
        )
        .adaptedEnvironment(key: RootElementKey.self, value: "root element")

        /// Force a layout of the element in the outer view.
        view.layoutIfNeeded()

        /// Now we can verify that the environment was propagated correctly.
        /// We will check both the `inheritedEnvironment` and an environment read
        /// off of an `EnvironmentReader` to ensure end to end consistency.

        XCTAssertEqual(view1.inheritedBlueprintEnvironment?[ViewKey.self], "view level environment")
        XCTAssertEqual(view1.inheritedBlueprintEnvironment?[RootElementKey.self], "root element")
        XCTAssertEqual(view1.inheritedBlueprintEnvironment?[InnerBlueprintViewKey.self], nil)
        XCTAssertEqual(readEnvironment1[ViewKey.self], "view level environment")
        XCTAssertEqual(readEnvironment1[RootElementKey.self], "root element")
        XCTAssertEqual(readEnvironment1[InnerBlueprintViewKey.self], nil)

        XCTAssertEqual(view2.inheritedBlueprintEnvironment?[ViewKey.self], "view level environment")
        XCTAssertEqual(view2.inheritedBlueprintEnvironment?[RootElementKey.self], "root element")
        XCTAssertEqual(view2.inheritedBlueprintEnvironment?[InnerBlueprintViewKey.self], "inner blueprint view")
        XCTAssertEqual(readEnvironment2[ViewKey.self], "view level environment")
        XCTAssertEqual(readEnvironment2[RootElementKey.self], "root element")
        XCTAssertEqual(readEnvironment2[InnerBlueprintViewKey.self], "inner blueprint view")

        enum ViewKey: EnvironmentKey { static let defaultValue: String? = nil }
        enum RootElementKey: EnvironmentKey { static let defaultValue: String? = nil }
        enum InnerBlueprintViewKey: EnvironmentKey { static let defaultValue: String? = nil }

        final class ViewWrappingBlueprintView: UIView {
            let blueprintView = BlueprintView()

            override init(frame: CGRect) {
                super.init(frame: frame)
                addSubview(blueprintView)
            }

            required init?(coder: NSCoder) { fatalError() }
        }

        struct TestElement<View: UIView>: Element {

            var view: (() -> View)?
            var child: Element?

            var content: ElementContent {
                if let child = child {
                    return .init(child: child)
                } else {
                    return .init(intrinsicSize: .zero)
                }
            }

            func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
                guard let view = view else {
                    return nil
                }

                return ViewDescription(View.self) { config in
                    config.builder = view
                }
            }
        }
    }

    func test_lifecycleEvents() {
        var events: [LifecycleTestEvent] = []
        var expectedEvents: [LifecycleTestEvent] = []

        let element = LifecycleTestElement(
            onAppear: {
                events.append(.appear(1))
            },
            onDisappear: {
                events.append(.disappear(1))
            },
            wrapped: LifecycleTestElement(
                onAppear: {
                    events.append(.appear(2))
                },
                onDisappear: {
                    events.append(.disappear(2))
                },
                wrapped: nil
            )
        )

        let view = BlueprintView()

        XCTAssertEqual(events, expectedEvents)

        // Add element before visible

        view.element = element
        view.ensureLayoutPass()

        XCTAssertEqual(events, expectedEvents)

        // Become visible

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(view)

        expectedEvents.append(.appear(1))
        expectedEvents.append(.appear(2))
        XCTAssertEqual(events, expectedEvents)

        // Remove element while visible

        view.element = nil
        view.ensureLayoutPass()

        expectedEvents.append(.disappear(1))
        expectedEvents.append(.disappear(2))
        XCTAssertEqual(events, expectedEvents)

        // Add element while visible

        view.element = element
        view.ensureLayoutPass()

        expectedEvents.append(.appear(1))
        expectedEvents.append(.appear(2))
        XCTAssertEqual(events, expectedEvents)

        // Become not visible while element is set

        view.removeFromSuperview()

        expectedEvents.append(.disappear(1))
        expectedEvents.append(.disappear(2))
        XCTAssertEqual(events, expectedEvents)

        // Remove element while not visible

        view.element = nil
        view.ensureLayoutPass()

        XCTAssertEqual(events, expectedEvents)
    }

    func test_onAppearAfterViewUpdates() {
        let childViewDescriptionApplied = expectation(description: "child view description applied")
        let parentAppeared = expectation(description: "parent appeared")

        let element = LifecycleTestElement(
            onAppear: {
                parentAppeared.fulfill()
            },
            onDisappear: {},
            wrapped: CallbackElement(onViewDescriptionApplied: {
                childViewDescriptionApplied.fulfill()
            })
        )

        let view = BlueprintView()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.addSubview(view)

        view.element = element
        view.ensureLayoutPass()

        // Check that parent element lifecycle callbacks happen *after* view updates
        // of their children, so things like focus triggers can be set up.
        wait(for: [childViewDescriptionApplied, parentAppeared], timeout: 1, enforceOrder: true)
    }

    func test_intrinsicContentSize_noElement() {
        let view = BlueprintView()

        let noIntrinsicMetricSize = CGSize(
            width: UIView.noIntrinsicMetric,
            height: UIView.noIntrinsicMetric
        )

        XCTAssertEqual(view.intrinsicContentSize, noIntrinsicMetricSize)
    }

    func test_intrinsicContentSize_element() {
        let view = BlueprintView()

        let space: CGFloat = 100.0 * 100

        func setElement() {
            view.element = MeasurableElement { constraint in

                let width = constraint.width.constrainedValue ?? 100.0

                return CGSize(
                    width: width,
                    height: space / width
                )
            }
        }

        setElement()

        // Test the behavior of no width – should be an unconstrained measurement.

        view.frame.size.width = 0

        XCTAssertEqual(
            view.intrinsicContentSize,
            CGSize(width: 100, height: 100)
        )

        // Constrained width should use that to measure.

        view.frame.size.width = 50

        XCTAssertEqual(
            view.intrinsicContentSize,
            CGSize(width: 50, height: 200)
        )

        // Setting the element should not change the result.

        setElement()

        XCTAssertEqual(
            view.intrinsicContentSize,
            CGSize(width: 50, height: 200)
        )
    }

    func test_measurement_caching() {
        let view = BlueprintView()

        var measureCount = 0

        func makeElement(size: CGSize) -> Element {
            MeasurableElement { constraint in
                measureCount += 1
                return size
            }
        }

        view.element = makeElement(size: .init(
            width: 13,
            height: 99
        ))

        // Ensure that the measurement is cached

        _ = view.intrinsicContentSize
        XCTAssertEqual(measureCount, 1)
        _ = view.sizeThatFits(.init(width: 50, height: 100))
        XCTAssertEqual(measureCount, 2)

        // Measuring again should be cached.

        _ = view.intrinsicContentSize
        _ = view.sizeThatFits(.init(width: 50, height: 100))
        XCTAssertEqual(measureCount, 2)

        // Measuring in a different size should be cached.

        _ = view.sizeThatFits(.init(width: 100, height: 200))
        XCTAssertEqual(measureCount, 3)

        // View size hasn't changed, so this should not re-measure.

        _ = view.intrinsicContentSize
        XCTAssertEqual(measureCount, 3)

        // Changing the element should re-measure

        let size2 = CGSize(
            width: 42,
            height: 7
        )

        view.element = makeElement(size: size2)

        XCTAssertEqual(view.intrinsicContentSize, size2)
        XCTAssertEqual(measureCount, 4)

        XCTAssertEqual(view.sizeThatFits(.init(width: 100, height: 200)), size2)
        XCTAssertEqual(measureCount, 5)

        // If the environment goes from empty to empty, no measurement should occur.

        view.environment = .empty

        XCTAssertEqual(view.intrinsicContentSize, size2)
        XCTAssertEqual(measureCount, 5)

        XCTAssertEqual(view.sizeThatFits(.init(width: 100, height: 200)), size2)
        XCTAssertEqual(measureCount, 5)

        // Changing the environment should re-measure (any change should do,
        // the environment has no concept of equality presently).

        var newEnv = Environment.empty
        newEnv.safeAreaInsets = UIEdgeInsets(top: 1, left: 2, bottom: 3, right: 4)
        view.environment = newEnv

        XCTAssertEqual(view.intrinsicContentSize, size2)
        XCTAssertEqual(measureCount, 6)

        XCTAssertEqual(view.sizeThatFits(.init(width: 100, height: 200)), size2)
        XCTAssertEqual(measureCount, 7)

        // Changing the environment inheritance since we cannot currently equate environments.

        view.automaticallyInheritsEnvironmentFromContainingBlueprintViews.toggle()

        XCTAssertEqual(view.intrinsicContentSize, size2)
        XCTAssertEqual(measureCount, 8)

        XCTAssertEqual(view.sizeThatFits(.init(width: 100, height: 200)), size2)
        XCTAssertEqual(measureCount, 9)

        // ...Finally ensure that no further changes do not re-measure.

        XCTAssertEqual(view.intrinsicContentSize, size2)
        XCTAssertEqual(measureCount, 9)

        XCTAssertEqual(view.sizeThatFits(.init(width: 100, height: 200)), size2)
        XCTAssertEqual(measureCount, 9)
    }

    func test_sizeThatFits_cache() {
        let view = BlueprintView()

        var measureCount = 0

        func makeElement(size: CGSize) -> Element {
            MeasurableElement { constraint in
                measureCount += 1
                return size
            }
        }

        view.element = makeElement(size: CGSize(
            width: 13,
            height: 99
        ))

        // Query sizeThatFits so that it is cached.
        _ = view.sizeThatFits(CGSize(width: 100, height: 200))
        XCTAssertEqual(measureCount, 1)

        _ = view.sizeThatFits(CGSize(width: 100, height: 200))
        // Re-querying sizeThatFits without changing the size should skip measurement.
        XCTAssertEqual(measureCount, 1)

        _ = view.sizeThatFits(CGSize(width: 150, height: 200))
        // sizeThatFits with a new size should re-measure.
        XCTAssertEqual(measureCount, 2)

        let size = CGSize(
            width: 42,
            height: 7
        )

        view.element = makeElement(size: size)
        // Changing the element should cause another measurement.
        XCTAssertEqual(view.sizeThatFits(CGSize(width: 150, height: 200)), size)
        XCTAssertEqual(measureCount, 3)
    }

    func test_sizeThatFits_remeasuresWhenOnlyTheWindowResizes() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 700, height: 700))

        var measureCount = 0
        let view = BlueprintView(element: WindowSizeMeasuringElement { windowSize in
            measureCount += 1
            return CGSize(width: windowSize.width / 2, height: 10)
        })
        view.frame = CGRect(x: 0, y: 0, width: 343, height: 600)
        window.addSubview(view)

        let fittingSize = CGSize(width: 343, height: 600)

        XCTAssertEqual(view.sizeThatFits(fittingSize), CGSize(width: 350, height: 10))
        XCTAssertEqual(view.sizeThatFits(fittingSize), CGSize(width: 350, height: 10))
        XCTAssertEqual(measureCount, 1)

        // The view's bounds and the fitting size stay the same.
        window.frame.size.width = 500

        XCTAssertEqual(view.sizeThatFits(fittingSize), CGSize(width: 250, height: 10))
        XCTAssertEqual(measureCount, 2)
    }

    func test_layout_rendersWithTheNewWindowSizeWhenOnlyTheWindowResizes() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 700, height: 700))

        let view = BlueprintView(element: WindowSizeMeasuringElement { _ in .zero })
        view.frame = CGRect(x: 0, y: 0, width: 343, height: 100)
        window.addSubview(view)
        view.layoutIfNeeded()

        XCTAssertEqual(view.rootNativeElementViews.first?.tag, 700)

        // The view's bounds stay the same, so UIKit lays it out only when asked to.
        window.frame.size.width = 500
        view.setNeedsLayout()
        view.layoutIfNeeded()

        XCTAssertEqual(view.rootNativeElementViews.first?.tag, 500)
    }

    func test_intrinsicContentSize_updatesWhenOnlyTheWindowResizes() {
        let (window, view) = makeWindowWithFixedWidthAutoLayoutView()
        window.layoutIfNeeded()

        XCTAssertEqual(view.bounds.height, 70)

        // The constraints keep the view's width, so Auto Layout keeps its intrinsic size
        // until the view invalidates it.
        window.frame.size.width = 500
        view.setNeedsLayout()
        window.layoutIfNeeded()

        XCTAssertEqual(view.bounds.height, 50)
    }

    func test_intrinsicContentSize_updatesWhenTheWindowResizesBeforeAPendingRender() {
        let (window, view) = makeWindowWithFixedWidthAutoLayoutView()
        window.layoutIfNeeded()

        // Auto Layout reads the intrinsic size again before the view renders its new element.
        let element = view.element
        view.element = element
        window.updateConstraintsIfNeeded()

        window.frame.size.width = 500
        view.setNeedsLayout()
        window.layoutIfNeeded()

        XCTAssertEqual(view.bounds.height, 50)
    }

    func test_intrinsicContentSize_usesTheViewsWidthOnFirstLayout() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

        let view = BlueprintView(element: WrappingTextLikeElement())
        view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(view)

        // No height constraint, so Auto Layout sizes the view by its intrinsic height. It first
        // reads that height before the view has a width.
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: window.topAnchor),
            view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: window.trailingAnchor),
        ])

        window.layoutIfNeeded()

        XCTAssertEqual(view.bounds.size, CGSize(width: 390, height: 40))
    }

    func test_intrinsicContentSize_updatesWhenOnlyTheViewsWidthChanges() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

        let view = BlueprintView(element: WrappingTextLikeElement())
        view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(view)

        let widthConstraint = view.widthAnchor.constraint(equalToConstant: 390)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: window.topAnchor),
            view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            widthConstraint,
        ])

        window.layoutIfNeeded()
        XCTAssertEqual(view.bounds.size, CGSize(width: 390, height: 40))

        // The window keeps its size.
        widthConstraint.constant = 150
        window.layoutIfNeeded()

        XCTAssertEqual(view.bounds.size, CGSize(width: 150, height: 120))
    }

    func test_layout_rendersOnceWhenTheWidthOfAViewLaidOutByFrameChanges() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

        let metricsDelegate = TestMetricsDelegate()
        let view = BlueprintView(element: WrappingTextLikeElement())
        view.metricsDelegate = metricsDelegate
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 100)
        window.addSubview(view)
        window.layoutIfNeeded()

        XCTAssertEqual(metricsDelegate.metrics.count, 1)

        view.frame.size.width = 150
        window.layoutIfNeeded()

        XCTAssertEqual(metricsDelegate.metrics.count, 2)
        XCTAssertEqual(view.bounds.size, CGSize(width: 150, height: 100))
    }

    func test_intrinsicContentSize_settlesWhenTheViewsWidthFollowsItsIntrinsicWidth() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 844))

        let metricsDelegate = TestMetricsDelegate()
        let view = BlueprintView(element: WrappingTextLikeElement())
        view.metricsDelegate = metricsDelegate
        view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(view)

        // Only the intrinsic size sets the view's width, up to the window's width. Each width
        // change invalidates the intrinsic size, so Auto Layout measures the view again until
        // its width stops changing.
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: window.topAnchor),
            view.centerXAnchor.constraint(equalTo: window.centerXAnchor),
            view.widthAnchor.constraint(lessThanOrEqualTo: window.widthAnchor),
        ])

        window.layoutIfNeeded()

        // Three 130-point words fit on a line in 400 points.
        XCTAssertEqual(view.bounds.size, CGSize(width: 390, height: 40))

        let renderCount = metricsDelegate.metrics.count
        view.setNeedsLayout()
        window.layoutIfNeeded()

        XCTAssertEqual(view.bounds.size, CGSize(width: 390, height: 40))
        XCTAssertEqual(metricsDelegate.metrics.count, renderCount, "Renders after the view settled")
    }

    @MainActor
    func test_layout_stopsMeasuringAgainWhenTheViewsWidthNeverSettles() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 1000))

        let metricsDelegate = TestMetricsDelegate()
        let view = BlueprintView(element: WrappingTextLikeElement())
        view.metricsDelegate = metricsDelegate
        view.translatesAutoresizingMaskIntoConstraints = false
        view.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
        view.setContentCompressionResistancePriority(UILayoutPriority(1), for: .horizontal)
        window.addSubview(view)

        // The width follows the height, and the height gets shorter as the width grows: at 140
        // points wide, six lines make the view 120 points tall, so 840 points wide, where one line
        // makes it 20 points tall, so 140 points wide again.
        let aspectRatioConstraint = view.widthAnchor.constraint(equalTo: view.heightAnchor, multiplier: 7)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: window.topAnchor),
            view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            aspectRatioConstraint,
        ])

        // Breaks the loop so a regression fails instead of hanging.
        metricsDelegate.didRender = { [unowned metricsDelegate] in
            if metricsDelegate.metrics.count == 50 {
                aspectRatioConstraint.isActive = false
            }
        }

        window.layoutIfNeeded()

        // The first update in the window, one per width change up to the limit, and the last
        // update, which no longer invalidates.
        let expectedRenderCount = BlueprintView.maximumWidthChangeInvalidationsPerRunLoopTurn + 2
        XCTAssertEqual(metricsDelegate.metrics.count, expectedRenderCount)

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        window.layoutIfNeeded()

        XCTAssertEqual(metricsDelegate.metrics.count, expectedRenderCount, "Renders in a later turn")
    }

    @MainActor
    func test_intrinsicContentSize_updatesForWidthChangesAgainInALaterRunLoopTurn() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

        let view = BlueprintView(element: WrappingTextLikeElement())
        view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(view)

        let widthConstraint = view.widthAnchor.constraint(equalToConstant: 390)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: window.topAnchor),
            view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            widthConstraint,
        ])

        window.layoutIfNeeded()

        // Uses up this turn's width change invalidations, each of which updates the height.
        for index in 0..<BlueprintView.maximumWidthChangeInvalidationsPerRunLoopTurn {
            let isNarrow = index.isMultiple(of: 2)
            widthConstraint.constant = isNarrow ? 150 : 390
            window.layoutIfNeeded()

            XCTAssertEqual(view.bounds.size, isNarrow ? CGSize(width: 150, height: 120) : CGSize(width: 390, height: 40))
        }

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))

        widthConstraint.constant = 260
        window.layoutIfNeeded()

        XCTAssertEqual(view.bounds.size, CGSize(width: 260, height: 60))
    }

    /// A view whose height is `windowSize.width / 10`, in a 700-point-wide window, with
    /// constraints that fix its width.
    private func makeWindowWithFixedWidthAutoLayoutView() -> (UIWindow, BlueprintView) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 700, height: 700))

        let view = BlueprintView(element: WindowSizeMeasuringElement { windowSize in
            CGSize(width: 100, height: windowSize.width / 10)
        })
        view.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(view)

        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: window.topAnchor),
            view.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            view.widthAnchor.constraint(equalToConstant: 343),
        ])

        return (window, view)
    }

    func test_rotation_rendersOnceInTheRotatedWindow_whenTheViewResizesWithTheWindow() {
        let fixture = WindowRotationFixture()
        fixture.view.frame = fixture.window.bounds
        fixture.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        fixture.window.layoutIfNeeded()

        assertRotationRendersOnceAndMeasuresOnce(fixture) {
            fixture.rotateWindow()
            fixture.window.layoutIfNeeded()
        }

        XCTAssertEqual(fixture.view.bounds.size, CGSize(width: 844, height: 390))
    }

    func test_rotation_rendersOnceInTheRotatedWindow_whenTheViewKeepsItsSize() {
        let fixture = WindowRotationFixture()
        fixture.view.frame = CGRect(x: 0, y: 0, width: 343, height: 100)
        fixture.window.layoutIfNeeded()

        assertRotationRendersOnceAndMeasuresOnce(fixture) {
            fixture.rotateWindow()
            // UIKit doesn't lay out a view whose size stays the same, so its host asks for a layout.
            fixture.view.setNeedsLayout()
            fixture.window.layoutIfNeeded()
        }

        XCTAssertEqual(fixture.view.bounds.size, CGSize(width: 343, height: 100))
    }

    /// Checks that `rotate` renders the view once, with the rotated window's size, and that the
    /// view measures once in the rotated window and then reuses that measurement.
    private func assertRotationRendersOnceAndMeasuresOnce(
        _ fixture: WindowRotationFixture,
        rotate: () -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let fittingSize = CGSize(width: 343, height: 600)

        XCTAssertEqual(fixture.renderCount, 1, "Renders before rotating", file: file, line: line)
        XCTAssertEqual(fixture.view.rootNativeElementViews.first?.tag, 390, file: file, line: line)
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 195, height: 10), file: file, line: line)
        XCTAssertEqual(fixture.measureCount, 1, "Measurements before rotating", file: file, line: line)

        rotate()

        XCTAssertEqual(fixture.renderCount, 2, "Renders after rotating", file: file, line: line)
        XCTAssertEqual(fixture.view.rootNativeElementViews.first?.tag, 844, file: file, line: line)

        // Another layout pass in the same window doesn't render again.
        fixture.view.setNeedsLayout()
        fixture.window.layoutIfNeeded()
        XCTAssertEqual(fixture.renderCount, 2, "Renders after another layout pass", file: file, line: line)

        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 422, height: 10), file: file, line: line)
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 422, height: 10), file: file, line: line)
        XCTAssertEqual(fixture.measureCount, 2, "Measurements after rotating", file: file, line: line)
    }

    func test_didMoveToWindow_reattachingToTheSameWindow_doesNotRenderAgain() {
        let fixture = WindowRotationFixture()
        let fittingSize = CGSize(width: 343, height: 600)
        fixture.view.frame = fixture.window.bounds
        fixture.window.layoutIfNeeded()

        XCTAssertEqual(fixture.renderCount, 1)
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 195, height: 10))
        XCTAssertEqual(fixture.measureCount, 1)

        // Simulates a navigation push and pop: UIKit removes the view from the window and adds
        // it back, so `didMoveToWindow()` runs both times. Nothing else changes, so the view
        // should neither measure nor render again.
        fixture.view.removeFromSuperview()
        fixture.window.addSubview(fixture.view)
        fixture.window.layoutIfNeeded()

        XCTAssertEqual(fixture.renderCount, 1, "Renders after reattaching to the same window")
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 195, height: 10))
        XCTAssertEqual(fixture.measureCount, 1, "Measurements after reattaching to the same window")
    }

    func test_didMoveToWindow_movingToAnotherWindowOfTheSameSize_doesNotRenderAgain() {
        let fixture = WindowRotationFixture()
        let fittingSize = CGSize(width: 343, height: 600)
        fixture.view.frame = fixture.window.bounds
        fixture.window.layoutIfNeeded()

        XCTAssertEqual(fixture.renderCount, 1)
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 195, height: 10))
        XCTAssertEqual(fixture.measureCount, 1)

        let otherWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        otherWindow.addSubview(fixture.view)
        otherWindow.layoutIfNeeded()

        XCTAssertEqual(fixture.renderCount, 1, "Renders after moving to another window of the same size")
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 195, height: 10))
        XCTAssertEqual(fixture.measureCount, 1, "Measurements after moving to another window of the same size")
    }

    func test_didMoveToWindow_movingToAWindowOfADifferentSize_rendersWithTheNewWindowSize() {
        let fixture = WindowRotationFixture()
        let fittingSize = CGSize(width: 343, height: 600)
        fixture.view.frame = fixture.window.bounds
        fixture.window.layoutIfNeeded()

        XCTAssertEqual(fixture.renderCount, 1)
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 195, height: 10))
        XCTAssertEqual(fixture.measureCount, 1)

        let smallWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        smallWindow.addSubview(fixture.view)
        smallWindow.layoutIfNeeded()

        XCTAssertEqual(fixture.renderCount, 2, "Renders after moving to a differently sized window")
        XCTAssertEqual(fixture.view.rootNativeElementViews.first?.tag, 320)
        XCTAssertEqual(fixture.view.sizeThatFits(fittingSize), CGSize(width: 160, height: 10))
        XCTAssertEqual(fixture.measureCount, 2, "Measurements after moving to a differently sized window")
    }

    func test_didMoveToWindow_reattachingNestedBlueprintView_picksUpChangedInheritedEnvironment() {
        enum ThemeKey: EnvironmentKey {
            static let defaultValue = "default"
        }

        struct ContainerElement: Element {
            var build: () -> UIView

            var content: ElementContent {
                ElementContent(intrinsicSize: .zero)
            }

            func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
                UIView.describe { config in
                    config.builder = build
                }
            }
        }

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let container = UIView(frame: window.bounds)

        let outerView = BlueprintView(element: ContainerElement { container })
        outerView.frame = window.bounds
        outerView.environment[ThemeKey.self] = "light"
        window.addSubview(outerView)

        var renderedTheme: String?
        let innerView = BlueprintView(element: EnvironmentReader { environment in
            renderedTheme = environment[ThemeKey.self]
            return Empty()
        })
        innerView.frame = container.bounds
        container.addSubview(innerView)

        window.layoutIfNeeded()
        XCTAssertEqual(renderedTheme, "light")

        // Detach the inner view, change the outer view's environment, and reattach.
        innerView.removeFromSuperview()
        outerView.environment[ThemeKey.self] = "dark"
        window.layoutIfNeeded()

        container.addSubview(innerView)
        window.layoutIfNeeded()

        XCTAssertEqual(renderedTheme, "dark")
    }

    func test_didMoveToWindow_reattachingToTheSameWindow_stillDeliversLifecycleCallbacks() {
        var events: [LifecycleTestEvent] = []

        let element = LifecycleTestElement(
            onAppear: {
                events.append(.appear(1))
            },
            onDisappear: {
                events.append(.disappear(1))
            },
            wrapped: nil
        )

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let view = BlueprintView(element: element)
        view.ensureLayoutPass()

        window.addSubview(view)

        XCTAssertEqual(events, [.appear(1)])

        view.removeFromSuperview()
        window.addSubview(view)

        XCTAssertEqual(events, [.appear(1), .disappear(1), .appear(1)])
    }

    func test_lifecycleCallbacks_dont_cause_crash() {

        let expectation = expectation(description: "Re-rendered")

        withHostedView { view in

            var hasRerendered = false

            func render() {
                view.element = SimpleViewElement(color: .black).onAppear {

                    /// Simulate an onAppear event triggering a re-render.

                    if hasRerendered == false {
                        hasRerendered = true
                        render()

                        expectation.fulfill()
                    }
                }

                view.layoutIfNeeded()
            }

            render()
        }

        waitForExpectations(timeout: 1)
    }

    func test_metrics_delegate_completedRenderWith() {
        let testMetricsDelegate = TestMetricsDelegate()

        let view = BlueprintView()
        view.metricsDelegate = testMetricsDelegate

        view.setNeedsLayout()
        view.layoutIfNeeded()

        guard let metric = testMetricsDelegate.metrics.first else {
            XCTFail("No metric generated")
            return
        }

        XCTAssertTrue(metric.totalDuration > 0)
        XCTAssertTrue(metric.layoutDuration > 0)
        XCTAssertTrue(metric.viewUpdateDuration > 0)

        // Sanity check that total duration is the sum of the two components.
        // `accuracy` is generous to account for any accumated error during arithmetic.
        XCTAssertEqual(
            metric.totalDuration, metric.layoutDuration + metric.viewUpdateDuration,
            accuracy: metric.totalDuration.ulp * 2
        )
    }
}

fileprivate struct MeasurableElement: Element {

    var validate: (SizeConstraint) -> CGSize

    var content: ElementContent {
        ElementContent { constraint -> CGSize in
            validate(constraint)
        }
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        nil
    }
}

/// Measures like wrapping text: six 130-point words on 20-point lines, all on one line without a
/// width, and as many per line as fit in a narrower width.
fileprivate struct WrappingTextLikeElement: Element {

    var content: ElementContent {
        ElementContent { constraint -> CGSize in
            let wordCount: CGFloat = 6
            let wordWidth: CGFloat = 130
            let lineHeight: CGFloat = 20

            guard let width = constraint.width.constrainedValue else {
                return CGSize(width: wordCount * wordWidth, height: lineHeight)
            }

            let wordsPerLine = max(1, (width / wordWidth).rounded(.down))
            let lineCount = (wordCount / wordsPerLine).rounded(.up)
            return CGSize(width: min(wordCount, wordsPerLine) * wordWidth, height: lineCount * lineHeight)
        }
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        nil
    }
}

/// Measures from the window size, and renders a view tagged with the window's width.
fileprivate struct WindowSizeMeasuringElement: Element {

    var measure: (CGSize) -> CGSize

    var content: ElementContent {
        ElementContent(measureFunction: { _, environment in
            measure(environment.windowSize ?? .zero)
        })
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        UIView.describe { config in
            config[\.tag] = Int(context.environment.windowSize?.width ?? 0)
        }
    }
}

/// A view whose element reads the window size, in a 390 × 844 window, counting the view's
/// renders and measurements.
fileprivate final class WindowRotationFixture {

    final class Counter {
        var count = 0
    }

    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    let view: BlueprintView

    var renderCount: Int { metricsDelegate.metrics.count }
    var measureCount: Int { measurements.count }

    private let metricsDelegate = TestMetricsDelegate()
    private let measurements: Counter

    init() {
        let measurements = Counter()
        self.measurements = measurements

        view = BlueprintView(element: WindowSizeMeasuringElement { windowSize in
            measurements.count += 1
            return CGSize(width: windowSize.width / 2, height: 10)
        })
        view.metricsDelegate = metricsDelegate
        window.addSubview(view)
    }

    func rotateWindow() {
        window.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
    }
}

fileprivate struct SimpleViewElement: Element {

    var color: UIColor

    var content: ElementContent {
        ElementContent(intrinsicSize: CGSize(width: 100, height: 100))
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        UIView.describe { config in
            config[\.backgroundColor] = color
        }
    }

}

private struct TestElement1: Element {
    var tag: Int

    var content: ElementContent {
        ElementContent(intrinsicSize: .zero)
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        UIView.describe { config in
            config[\.tag] = tag
        }
    }
}

private struct TestElement2: Element {
    var tag: Int

    var content: ElementContent {
        ElementContent(intrinsicSize: .zero)
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        UIView.describe { config in
            config[\.tag] = tag
        }
    }
}

private struct TestContainer: Element {
    var children: [Element]

    var content: ElementContent {
        ElementContent(layout: TestLayout()) { builder in
            for child in children {
                builder.add(element: child)
            }
        }
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        nil
    }

    private class TestLayout: Layout {
        func sizeThatFits(
            proposal: SizeConstraint,
            subelements: Subelements,
            environment: Environment,
            cache: inout ()
        ) -> CGSize {
            .zero
        }

        func placeSubelements(
            in size: CGSize,
            subelements: Subelements,
            environment: Environment,
            cache: inout ()
        ) {
            for subelement in subelements {
                subelement.place(in: .zero)
            }
        }
    }
}

private struct IdentifiedElement: Element {
    var identifier: String

    var content: ElementContent {
        ElementContent(intrinsicSize: .zero)
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        UIView.describe { config in
            config[\.accessibilityIdentifier] = identifier
        }
    }
}

private struct CallbackElement: Element {
    var onViewDescriptionApplied: () -> Void

    var content: ElementContent {
        ElementContent(intrinsicSize: .zero)
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        UIView.describe { config in
            config.apply { _ in
                onViewDescriptionApplied()
            }
        }
    }
}

private struct LifecycleTestElement: Element {
    var onAppear: LifecycleCallback
    var onDisappear: LifecycleCallback

    var wrapped: Element?

    var content: ElementContent {
        if let wrapped = wrapped {
            return ElementContent(child: wrapped)
        } else {
            return ElementContent(intrinsicSize: .zero)
        }
    }

    func backingViewDescription(with context: ViewDescriptionContext) -> ViewDescription? {
        UIView.describe { config in
            config.onAppear = onAppear
            config.onDisappear = onDisappear
        }
    }
}

private enum LifecycleTestEvent: Equatable, CustomStringConvertible {
    case appear(Int)
    case disappear(Int)

    var description: String {
        switch self {
        case .appear(let i):
            return "appear(\(i))"
        case .disappear(let i):
            return "disappear(\(i))"
        }
    }
}

private class TestMetricsDelegate: BlueprintViewMetricsDelegate {

    var metrics: [BlueprintUI.BlueprintViewRenderMetrics] = []

    var didRender: (() -> Void)?

    func blueprintView(
        _ view: BlueprintUI.BlueprintView,
        completedRenderWith metrics: BlueprintUI.BlueprintViewRenderMetrics
    ) {
        self.metrics.append(metrics)
        didRender?()
    }
}
