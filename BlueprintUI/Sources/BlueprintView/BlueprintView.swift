import UIKit

/// A view that is responsible for displaying an `Element` hierarchy.
///
/// A view controller that renders content via Blueprint might look something
/// like this:
///
/// ```
/// final class HelloWorldViewController: UIViewController {
///
///    private var blueprintView = BlueprintView(element: nil)
///
///    override func viewDidLoad() {
///        super.viewDidLoad()
///
///        let rootElement = Label(text: "Hello, world!")
///        blueprintView.element = rootElement
///        view.addSubview(blueprintView)
///     }
///
///     override func viewDidLayoutSubviews() {
///         super.viewDidLayoutSubviews()
///         blueprintView.frame = view.bounds
///     }
///
/// }
/// ```
///
/// ## Window size changes
///
/// Elements can read the size of the view's window from ``Environment/windowSize``.
/// `BlueprintView` measures again when it is asked for a size after its window resizes, and
/// renders again on its next layout pass. UIKit does not lay out a view when only its window
/// resizes, though. If this view keeps its size and safe area while its window resizes, and an
/// element reads `windowSize`, call `setNeedsLayout()` on this view (for example, from the view
/// controller's `viewWillTransition(to:with:)`) so it renders with the new window size.
public final class BlueprintView: UIView {

    private(set) var needsViewHierarchyUpdate: Bool = true
    private var hasUpdatedViewHierarchy: Bool = false
    private var lastViewHierarchyUpdateBounds: CGRect = .zero
    /// Stays `nil` until the view updates in a window, so its first update in a window counts as a
    /// window size change and invalidates the intrinsic content size, even when the view kept its
    /// width: Auto Layout may hold a size measured before the view had this window's size. Don't seed
    /// this value earlier, for example in `didMoveToWindow()`.
    private var lastViewHierarchyUpdateWindowSize: CGSize?
    private var lastViewHierarchyUpdateDisplayScale: CGFloat?

    /// How many width changes have invalidated the intrinsic content size during layout since the
    /// last main run loop turn.
    private var widthChangeInvalidationCount = 0
    /// A view whose width depends on its own intrinsic size may never settle, and Auto Layout would
    /// otherwise keep measuring it inside one layout pass. A resize that needs the invalidation needs
    /// it once, and two leave room for a host that resizes the view twice in one turn. Each one beyond
    /// what a layout needs costs a render when the width never settles.
    static let maximumWidthChangeInvalidationsPerRunLoopTurn = 2

    /// Used to detect reentrant updates
    private var isInsideUpdate: Bool = false
    private var hasScheduledDeferredViewHierarchyUpdate: Bool = false
    #if DEBUG
    private var consecutiveDeferredViewHierarchyUpdateCount = 0
    private static let maximumConsecutiveDeferredViewHierarchyUpdateCount = 10
    #endif

    private let rootController: NativeViewController

    private var layoutResult: LayoutResultNode?

    private var sizesThatFit: [SizeConstraint: CGSize] = [:]

    /// The window size that the measurements in `sizesThatFit` were made with.
    private var sizesThatFitWindowSize: CGSize?

    /// A base environment used when laying out and rendering the element tree.
    ///
    /// Some keys will be overridden with the traits from the view itself. Eg, `windowSize`, `safeAreaInsets`, etc.
    ///
    /// If this blueprint view is within another blueprint view, the environment of the parent view
    /// will be inherited by this view if `automaticallyInheritsEnvironmentFromContainingBlueprintViews`
    /// is enabled. In the case of matching keys in both the inherited environment and the provided
    /// environment, the values from this environment will take priority over the inherited environment.
    public var environment: Environment {
        didSet {
            // Shortcut: If both environments were empty, nothing changed.
            if oldValue.isEmpty && environment.isEmpty { return }

            setNeedsViewHierarchyUpdate()
        }
    }

    ///
    /// If `true`, then Blueprint will automatically inherit the  ``Environment`` from the nearest
    /// parent ``BlueprintView`` in the view hierarchy.
    ///
    /// If `false`, then only the values from ``BlueprintView/environment`` will be used to
    /// seed the environment passed to the element hierarchy.
    ///
    /// This property is recursive – if the nearest parent ``BlueprintView`` also sets this property to
    /// true, then you will inherit the ``Environment`` from that view's parent ``BlueprintView``, and so on.
    ///
    /// Defaults to `true`.
    ///
    public var automaticallyInheritsEnvironmentFromContainingBlueprintViews: Bool = true {
        didSet {
            if oldValue == automaticallyInheritsEnvironmentFromContainingBlueprintViews {
                return
            }

            setNeedsViewHierarchyUpdate()
        }
    }

    /// The root element that is displayed within the view.
    public var element: Element? {
        didSet {
            // Minor performance optimization: We do not need to update anything if the element remains nil.
            if oldValue == nil && element == nil {
                return
            }

            Logger.logElementAssigned(view: self)

            setNeedsViewHierarchyUpdate()
        }
    }

    /// We need to invalidateIntrinsicContentSize when `bound.size` changes for Auto Layout to work correctly.
    public override var bounds: CGRect {
        didSet {
            guard oldValue.size != bounds.size else { return }

            invalidateIntrinsicContentSize()
        }
    }

    /// An optional explicit layout mode for this view. If `nil`, this view will inherit the layout
    /// mode of its nearest ancestor or use ``LayoutMode/default`` if it has no ancestor.
    public var layoutMode: LayoutMode? {
        didSet {
            if layoutMode != oldValue {
                setNeedsViewHierarchyUpdate()
            }
        }
    }

    /// An optional name to help identify this view
    public var name: String?

    /// Provides performance metrics about the duration of layouts, updates, etc.
    public weak var metricsDelegate: BlueprintViewMetricsDelegate? = nil

    /// Defaults to `false`. If enabled, Blueprint will pass through any touches
    /// not recieved by an element to the view hierarchy behind the `BlueprintView`.
    public var passThroughTouches: Bool = false {
        didSet {
            if oldValue != passThroughTouches {
                setNeedsViewHierarchyUpdate()
            }
        }
    }

    private var isVisible: Bool = false {
        didSet {
            switch (oldValue, isVisible) {
            case (false, true):
                handleAppeared()
            case (true, false):
                handleDisappeared()
            default: break
            }
        }
    }

    /// Instantiates a view with the given element
    ///
    /// - parameter element: The root element that will be displayed in the view.
    /// - parameter environment: A base environment to render elements with. Defaults to `.empty`.
    public required init(element: Element?, environment: Environment = .empty) {

        self.element = element
        self.environment = environment

        rootController = NativeViewController(
            node: NativeViewNode(
                content: PassthroughView.describe { _ in },
                // Because no layout update occurs here, passing an empty environment is fine;
                // the correct environment will be passed during update.
                environment: .empty,
                layoutAttributes: LayoutAttributes(),
                children: []
            )
        )

        super.init(frame: CGRect.zero)

        backgroundColor = .white
        addSubview(rootController.view)
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentHuggingPriority(.defaultHigh, for: .vertical)

        NotificationCenter
            .default
            .addObserver(
                self,
                selector: #selector(defaultLayoutModeChanged(notification:)),
                name: .defaultLayoutModeChanged,
                object: nil
            )
    }

    public convenience override init(frame: CGRect) {
        self.init(element: nil)
        self.frame = frame
    }

    @available(*, unavailable)
    public required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not available for BlueprintView.")
    }

    deinit {
        // Layout-mode changes may never be posted, so release the registration eagerly.
        NotificationCenter.default.removeObserver(self, name: .defaultLayoutModeChanged, object: nil)
    }

    ///
    /// Measures the size needed to display the view within the given constraining size,
    /// by measuring the current `element` of the `BlueprintView`.
    ///
    /// If you would like to not constrain the measurement in a given axis,
    /// pass `0.0` or `.greatestFiniteMagnitude` for that axis, eg:
    ///
    /// ```
    /// // Measures with a width of 100, and no height constraint.
    /// blueprintView.sizeThatFits(CGSize(width: 100.0, height: 0.0))
    ///
    /// // Measures with a height of 100, and no width constraint.
    /// blueprintView.sizeThatFits(CGSize(width: 0.0, height: 100.0))
    ///
    /// // Measures unconstrained in both axes.
    /// blueprintView.sizeThatFits(.zero)
    /// ```
    ///
    public override func sizeThatFits(_ fittingSize: CGSize) -> CGSize {

        func measurementConstraint(with size: CGSize) -> SizeConstraint {

            let unconstrainedValues: Set<CGFloat> = [0.0, .greatestFiniteMagnitude, .infinity]

            let widthUnconstrained = unconstrainedValues.contains(size.width)
            let heightUnconstrained = unconstrainedValues.contains(size.height)

            return SizeConstraint(
                width: widthUnconstrained ? .unconstrained : .atMost(size.width),
                height: heightUnconstrained ? .unconstrained : .atMost(size.height)
            )
        }

        return sizeThatFits(measurementConstraint(with: fittingSize))
    }

    /// Measures the size needed to display the view within the given `SizeConstraint`.
    /// by measuring the current `element` of the `BlueprintView`.
    public func sizeThatFits(_ constraint: SizeConstraint) -> CGSize {
        guard let element = element else {
            return .zero
        }

        // Elements can size themselves from `Environment.windowSize`, and the window can resize
        // without changing this view's bounds or the constraint it is measured in.
        let windowSize = window?.bounds.size
        if windowSize != sizesThatFitWindowSize {
            sizesThatFit.removeAll()
            sizesThatFitWindowSize = windowSize
        }

        if let cachedSize = sizesThatFit[constraint] {
            return cachedSize
        }

        let cacheName = "sizeThatFits:\(type(of: element))"

        Logger.logSizeThatFitsStart(
            view: self,
            description: cacheName
        )
        defer { Logger.logSizeThatFitsEnd(view: self) }

        let environment = makeEnvironment()
        let layoutMode = environment.layoutMode
        let renderContext = RenderContext(layoutMode: layoutMode)

        // Wrap in a RenderContext to ensure any out-of-band operations inherit the same context.
        let measurement = renderContext.perform {
            element.content.measure(
                in: constraint,
                environment: environment,
                cacheName: cacheName,
                layoutMode: layoutMode
            )
        }

        sizesThatFit[constraint] = measurement

        return measurement
    }

    ///
    /// Measures the size needed to display the view within then given constraining size,
    /// by measuring the current `element` of the `BlueprintView`.
    ///
    /// If you would like to not constrain the measurement in a given axis,
    /// pass `0.0` or `.greatestFiniteMagnitude` for that axis.
    ///
    public override func systemLayoutSizeFitting(
        _ targetSize: CGSize
    ) -> CGSize {
        /// For us, this is the same as `sizeThatFits`, since blueprint does not
        /// contain the same concept of constraints as Autolayout.
        sizeThatFits(targetSize)
    }

    ///
    /// Measures the size needed to display the view within then given constraining size,
    /// by measuring the current `element` of the `BlueprintView`.
    ///
    /// If you would like to not constrain the measurement in a given axis,
    /// pass `0.0` or `.greatestFiniteMagnitude` for that axis.
    ///
    public override func systemLayoutSizeFitting(
        _ targetSize: CGSize,
        withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
        verticalFittingPriority: UILayoutPriority
    ) -> CGSize {
        /// For us, this is the same as `sizeThatFits`, since blueprint does not
        /// contain the same concept of constraints as Autolayout.
        sizeThatFits(targetSize)
    }

    public override var intrinsicContentSize: CGSize {
        guard element != nil else {
            return CGSize(
                width: UIView.noIntrinsicMetric,
                height: UIView.noIntrinsicMetric
            )
        }

        func constraint() -> SizeConstraint {
            if bounds.width == 0 {
                return .unconstrained
            } else {
                return .init(width: bounds.width)
            }
        }

        return sizeThatFits(constraint())
    }

    public override var semanticContentAttribute: UISemanticContentAttribute {
        didSet {
            if semanticContentAttribute != oldValue {
                setNeedsViewHierarchyUpdate()
            }
        }
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()

        setNeedsViewHierarchyUpdate()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        updateViewHierarchyIfNeeded()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        isVisible = (window != nil)

        // Window size changes are checked in `updateViewHierarchyIfNeeded()`, and safe-area
        // changes arrive via `safeAreaInsetsDidChange()`. Still force a full invalidation when
        // attaching to a window with a different display scale, or when this view inherits an
        // environment from a containing `BlueprintView` (which may have changed while detached).
        // Otherwise – for example, when a navigation controller removes a top-level view on push
        // and adds it back on pop – avoid clearing measurement caches and re-rendering an
        // unchanged element tree.
        if let window = window, window.screen.scale != lastViewHierarchyUpdateDisplayScale {
            setNeedsViewHierarchyUpdate()
        } else if automaticallyInheritsEnvironmentFromContainingBlueprintViews, inheritedBlueprintEnvironment != nil {
            setNeedsViewHierarchyUpdate()
        } else {
            // Still ask for a layout pass: it applies any update that went pending while the
            // view was off-window – for example, one measured with a `nil` window size that
            // differs from the next window's size.
            setNeedsLayout()
        }
    }

    /// Ignore any touches on this view and (pass through) by returning nil if the default `hitTest` implementation returns this view.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let result = super.hitTest(point, with: event)

        if passThroughTouches {
            return result == self ? nil : result
        } else {
            return result
        }
    }

    /// Clears any sizing caches, invalidates the `intrinsicContentSize` of the
    /// view, and marks the view as needing a layout.
    @MainActor
    private func setNeedsViewHierarchyUpdate() {
        MainActor.preconditionIsolated(
            """
            setNeedsViewHierarchyUpdate() must only execute on the main actor.

            Examine your stack trace to determine what caused this to be called
            off of the main actor.
            """
        )

        invalidateIntrinsicContentSize()
        sizesThatFit.removeAll()

        if needsViewHierarchyUpdate {
            if isInsideUpdate {
                scheduleDeferredViewHierarchyUpdate()
            }

            return
        }

        needsViewHierarchyUpdate = true

        /// We use `UIView`'s layout pass to actually perform a hierarchy update.
        /// If a manual update is required, call `layoutIfNeeded()`.
        if isInsideUpdate {
            scheduleDeferredViewHierarchyUpdate()
        } else {
            setNeedsLayout()
        }
    }

    /// Schedules a coalesced view hierarchy update on a following main run loop turn.
    ///
    /// Used when an invalidation arrives while an update is already in progress — for example,
    /// UIKit keyboard and safe-area callbacks can fire synchronously mid-update and force a
    /// layout pass. Re-arming with `setNeedsLayout()` immediately would let a forcing
    /// `layoutIfNeeded()` re-dirty this view while the in-flight update still holds
    /// `isInsideUpdate`, preventing that forced layout from ever terminating, so the re-arm
    /// is deferred until the current update has unwound.
    @MainActor
    private func scheduleDeferredViewHierarchyUpdate() {
        guard hasScheduledDeferredViewHierarchyUpdate == false else { return }

        hasScheduledDeferredViewHierarchyUpdate = true
        recordDeferredViewHierarchyUpdate()

        Task { @MainActor [weak self] in
            guard let self else { return }

            hasScheduledDeferredViewHierarchyUpdate = false

            guard needsViewHierarchyUpdate else {
                resetDeferredViewHierarchyUpdateCount()
                return
            }

            setNeedsLayout()
        }
    }

    private func recordDeferredViewHierarchyUpdate() {
        Logger.logDeferredViewHierarchyUpdate(view: self)

        #if DEBUG
        consecutiveDeferredViewHierarchyUpdateCount += 1

        guard consecutiveDeferredViewHierarchyUpdateCount >= Self.maximumConsecutiveDeferredViewHierarchyUpdateCount else {
            return
        }

        Logger.logExcessiveDeferredViewHierarchyUpdates(
            view: self,
            count: consecutiveDeferredViewHierarchyUpdateCount
        )

        assertionFailure(
            """
            BlueprintView deferred \(consecutiveDeferredViewHierarchyUpdateCount) consecutive reentrant view hierarchy updates.
            Check for view callbacks that synchronously invalidate and force layout during Blueprint view updates.
            """
        )
        #endif
    }

    private func resetDeferredViewHierarchyUpdateCount() {
        #if DEBUG
        consecutiveDeferredViewHierarchyUpdateCount = 0
        #endif
    }

    @MainActor
    private func updateViewHierarchyIfNeeded() {
        MainActor.preconditionIsolated(
            """
            updateViewHierarchyIfNeeded() must only execute on the main actor.

            Examine your stack trace to determine what caused this to be called
            off of the main actor.
            """
        )

        let windowSize = window?.bounds.size
        let windowSizeChanged = windowSize != lastViewHierarchyUpdateWindowSize
        let widthChanged = bounds.width != lastViewHierarchyUpdateBounds.width

        guard needsViewHierarchyUpdate || bounds != lastViewHierarchyUpdateBounds || windowSizeChanged else { return }

        if isInsideUpdate {
            // A reentrant update was triggered from within the in-flight update, e.g. by a
            // safe-area or keyboard change synchronously forcing a layout pass. Defer it so
            // the current update can finish; the deferred pass picks up the latest state.
            setNeedsViewHierarchyUpdate()
            return
        }

        // Auto Layout may still hold an intrinsic size measured in the old window size or at the old
        // width, including the zero width before the first layout, even when an update was already
        // pending. The `bounds` observer's invalidation runs while Auto Layout applies the new frame,
        // and Auto Layout doesn't read the size again until some later pass, so content whose height
        // depends on its width, such as wrapping text, would keep its old height. Invalidating during
        // layout makes Auto Layout read the size again in this pass, so a view it sizes may render
        // twice; a view laid out by frame doesn't.
        //
        // The window's size doesn't depend on the view, so a window size change always invalidates.
        // The view's width can depend on its own intrinsic size, so width changes stop invalidating
        // past a limit until the next run loop turn, and a width that never settles keeps the size
        // Auto Layout already has.
        if windowSizeChanged {
            invalidateIntrinsicContentSize()
        } else if widthChanged, widthChangeInvalidationCount < Self.maximumWidthChangeInvalidationsPerRunLoopTurn {
            if widthChangeInvalidationCount == 0 {
                Task { @MainActor [weak self] in
                    self?.widthChangeInvalidationCount = 0
                }
            }

            widthChangeInvalidationCount += 1
            invalidateIntrinsicContentSize()
        }

        isInsideUpdate = true

        needsViewHierarchyUpdate = false
        lastViewHierarchyUpdateBounds = bounds
        lastViewHierarchyUpdateWindowSize = windowSize

        let startTime = CACurrentMediaTime()
        Logger.logLayoutStart(view: self)

        let environment = makeEnvironment()

        let rootCorrection = environment.roundingCorrection
        let rootOrigin = environment.roundingOrigin
        let rootFrame = CGRect(
            origin: .zero,
            size: bounds.size + rootCorrection.size
        )

        let layoutMode = environment.layoutMode
        let renderContext = RenderContext(layoutMode: layoutMode)

        // Perform layout.
        // Wrap in a RenderContext to ensure any out-of-band operations inherit the same context.
        layoutResult = renderContext.perform {
            element?.layout(
                frame: rootFrame,
                environment: environment,
                layoutMode: layoutMode
            )
        }

        // Flatten into tree of view descriptions
        let viewNodes = layoutResult?.resolve() ?? []

        let layoutEndTime = CACurrentMediaTime()
        Logger.logLayoutEnd(view: self)

        // The root controller is fixed, and its layout attributes are never applied.
        rootController.view.frame = bounds

        var rootNode = NativeViewNode(
            content: PassthroughView.describe { [weak self] config in
                config[\.passThroughTouches] = self?.passThroughTouches ?? false
            },
            environment: environment,
            layoutAttributes: LayoutAttributes(frame: rootFrame),
            children: viewNodes
        )

        let scale = window?.screen.scale ?? UIScreen.main.scale
        lastViewHierarchyUpdateDisplayScale = scale
        rootNode.round(from: rootOrigin, correction: rootCorrection, scale: scale)

        Logger.logViewUpdateStart(view: self)

        let updateResult = rootController.update(
            node: rootNode,
            context: .init(
                appearanceTransitionsEnabled: hasUpdatedViewHierarchy,
                viewIsVisible: isVisible
            )
        )

        hasUpdatedViewHierarchy = true
        isInsideUpdate = false

        /// We intentionally deliver our lifecycle callbacks (eg, `onAppear`,
        /// `onDisappear`, etc, _after_ we've marked our view as updated.
        /// This way, if an `onAppear` callback triggers a re-render, it is
        /// applied synchronously on the next layout pass rather than being
        /// treated as a reentrant update and deferred.

        for callback in updateResult.lifecycleCallbacks {
            callback()
        }

        if hasScheduledDeferredViewHierarchyUpdate == false {
            resetDeferredViewHierarchyUpdateCount()
        }

        Logger.logViewUpdateEnd(view: self)
        let viewUpdateEndTime = CACurrentMediaTime()

        metricsDelegate?.blueprintView(
            self,
            completedRenderWith: .init(
                layoutMode: layoutMode,
                startTimestamp: startTime,
                totalDuration: viewUpdateEndTime - startTime,
                layoutDuration: layoutEndTime - startTime,
                viewUpdateDuration: viewUpdateEndTime - layoutEndTime
            )
        )
    }

    var currentNativeViewControllers: [(path: ElementPath, node: NativeViewController)] {

        /// Perform an update if needed so that the node hierarchy is fully populated.
        updateViewHierarchyIfNeeded()

        /// rootViewNode always contains a simple UIView – its children represent the
        /// views that are actually generated by the root element.
        return rootController.children
    }

    /// Forces a synchronous layout, for testing purposes.
    @_spi(BlueprintDebugging)
    public func forceSynchronousLayout() {
        setNeedsViewHierarchyUpdate()
        updateViewHierarchyIfNeeded()
    }

    /// Dumps the result of the most recent layout, by recursing through the layout tree and calling
    /// the provided visitor on each node. By default, this prints to `stdout`.
    @_spi(BlueprintDebugging)
    public func dumpLayoutResult(
        visit: ((_ depth: Int, _ identifier: String, _ frame: CGRect) -> Void) = { depth, identifier, frame in
            let origin = "x \(frame.origin.x), y \(frame.origin.y)"
            let size = "\(frame.size.width) × \(frame.size.height)"
            let indent = String(repeating: "  ", count: depth)
            print("\(indent)\(identifier) \(origin), \(size)")
        }
    ) {
        layoutResult?.dump(visit: visit)
    }

    private func makeEnvironment() -> Environment {

        let inherited: Environment = {
            if
                self.automaticallyInheritsEnvironmentFromContainingBlueprintViews,
                let inherited = self.inheritedBlueprintEnvironment
            {
                return inherited
            } else {
                return .empty
            }
        }()

        var environment = inherited.merged(prioritizing: environment)

        if let displayScale = window?.screen.scale {
            environment.displayScale = displayScale
        }

        let layoutDirection = UIView.userInterfaceLayoutDirection(for: semanticContentAttribute)
        environment.layoutDirection = Environment.LayoutDirection(layoutDirection)

        environment.safeAreaInsets = safeAreaInsets

        if let window = window {
            environment.windowSize = window.bounds.size
        }

        if let layoutMode = layoutMode ?? RenderContext.current?.layoutMode {
            environment.layoutMode = layoutMode
        }

        return environment
    }

    private func handleAppeared() {
        rootController.traverse { node in
            node.onAppear?()
        }
    }

    private func handleDisappeared() {
        rootController.traverse { node in
            node.onDisappear?()
        }
    }

    @objc
    private func defaultLayoutModeChanged(notification: Notification) {
        // if this view has an explicit mode set we can ignore this
        guard layoutMode == nil else { return }

        // otherwise we should re-render
        setNeedsViewHierarchyUpdate()
    }
}


/// Provides performance information for blueprint layouts and updates.
public protocol BlueprintViewMetricsDelegate: AnyObject {

    func blueprintView(_ view: BlueprintView, completedRenderWith metrics: BlueprintViewRenderMetrics)

}


public struct BlueprintViewRenderMetrics {

    /// The layout mode used to render the view.
    public var layoutMode: LayoutMode

    /// The mach time in seconds at which the view render started (from `CACurrentMediaTime()`).
    public var startTimestamp: TimeInterval

    /// The total time it took to apply a new element.
    public var totalDuration: TimeInterval

    /// The time it took to lay out and measure the new element.
    public var layoutDuration: TimeInterval

    /// The time it took to update the on-screen views for the element.
    public var viewUpdateDuration: TimeInterval
}


extension BlueprintView {

    final class NativeViewController {

        private var viewDescription: ViewDescription
        private var layoutAttributes: LayoutAttributes

        private(set) var children: [(ElementPath, NativeViewController)]

        var onAppear: LifecycleCallback? {
            viewDescription.onAppear
        }

        var onDisappear: LifecycleCallback? {
            viewDescription.onDisappear
        }

        let view: UIView

        init(node: NativeViewNode) {
            viewDescription = node.viewDescription
            layoutAttributes = node.layoutAttributes
            children = []

            view = node.viewDescription.build()
            view.nativeViewNodeBlueprintEnvironment = node.environment
        }

        deinit {
            self.view.nativeViewNodeBlueprintEnvironment = nil
        }

        fileprivate func canUpdateFrom(node: NativeViewNode) -> Bool {
            node.viewDescription.viewType == type(of: view)
        }

        @MainActor
        fileprivate func update(node: NativeViewNode, context: UpdateContext) -> UpdateResult {
            MainActor.preconditionIsolated(
                """
                BlueprintView.NativeViewController.update(node:context:) must 
                only execute on the main actor.

                Examine your stack trace to determine what caused this to be 
                called off of the main actor.
                """
            )

            assert(node.viewDescription.viewType == type(of: view))

            viewDescription = node.viewDescription
            layoutAttributes = node.layoutAttributes

            view.nativeViewNodeBlueprintEnvironment = node.environment

            viewDescription.apply(to: view)

            // After this view's children are updated, allow it to run a layout pass.
            // This ensures backing view layout changes are contained in animation blocks.
            defer {
                view.layoutIfNeeded()
            }

            var result = UpdateResult()

            // Bail out fast if we do not have any children to manage.
            // This is a performance optimization for leaf elements, as the below update
            // pass is otherwise expensive to perform for empty elements.
            if children.isEmpty && node.children.isEmpty {
                return result
            }

            var oldChildren: [ElementPath: NativeViewController] = [:]
            oldChildren.reserveCapacity(children.count)

            let oldPaths: [ElementPath] = children.map { $0.0 }

            for (path, childController) in children {
                oldChildren[path] = childController
            }

            var newChildren: [(path: ElementPath, node: NativeViewController)] = []
            newChildren.reserveCapacity(node.children.count)

            let newPaths: [ElementPath] = node.children.map { $0.path }

            var usedKeys: Set<ElementPath> = []
            usedKeys.reserveCapacity(node.children.count)

            let pathsChanged = oldPaths != newPaths

            for index in node.children.indices {
                let (path, child) = node.children[index]

                guard usedKeys.contains(path) == false else {
                    fatalError("Duplicate view identifier")
                }
                usedKeys.insert(path)

                let contentView = node.viewDescription.contentView(in: view)

                if let controller = oldChildren[path], controller.canUpdateFrom(node: child) {

                    oldChildren.removeValue(forKey: path)
                    newChildren.append((path: path, node: controller))

                    let layoutTransition: LayoutTransition

                    if child.layoutAttributes != controller.layoutAttributes {
                        layoutTransition = child.viewDescription.layoutTransition
                    } else {
                        layoutTransition = .inherited
                    }
                    layoutTransition.perform {
                        child.viewDescription.applyBeforeLayout(to: controller.view)
                        child.layoutAttributes.apply(to: controller.view)

                        if pathsChanged {
                            // Only update the index of the view if the content of the parent view changed.
                            // This is a performance optimization, as this call is otherwise expensive if the index of the
                            // view did not change (it leads to the `contentView` having to check the index of the subview for no reason).
                            contentView.insertSubview(controller.view, at: index)
                        }

                        let childResult = controller.update(node: child, context: context)
                        result.merge(childResult)
                    }
                } else {
                    var controller: NativeViewController!

                    // Building the view and applying the initial layout and update need to be wrapped in
                    // performWithoutAnimation so they're not caught up inside an occuring transition.
                    UIView.performWithoutAnimation {
                        controller = NativeViewController(node: child)
                        child.layoutAttributes.apply(to: controller.view)
                        // So the view has a reasonable size during creation/allocation, do this afterwards.
                        child.viewDescription.applyBeforeLayout(to: controller.view)

                        contentView.insertSubview(controller.view, at: index)

                        if context.viewIsVisible, let onAppear = controller.onAppear {
                            result.lifecycleCallbacks.append(onAppear)
                        }

                        let childResult = controller.update(
                            node: child,
                            context: context.modified {
                                $0.appearanceTransitionsEnabled = false
                            }
                        )
                        result.merge(childResult)
                    }

                    newChildren.append((path: path, node: controller))

                    if context.appearanceTransitionsEnabled {
                        child.viewDescription.appearingTransition?.performAppearing(
                            view: controller.view,
                            layoutAttributes: child.layoutAttributes,
                            completion: {}
                        )
                    }
                }
            }

            for controller in oldChildren.values {
                func removeChild() {
                    controller.view.removeFromSuperview()
                }

                if context.viewIsVisible {
                    controller.traverse { node in
                        if let onDisappear = node.onDisappear {
                            result.lifecycleCallbacks.append(onDisappear)
                        }
                    }
                }

                if let transition = controller.viewDescription.disappearingTransition {
                    transition.performDisappearing(
                        view: controller.view,
                        layoutAttributes: controller.layoutAttributes,
                        completion: removeChild
                    )
                } else {
                    removeChild()
                }
            }

            children = newChildren

            return result
        }

        /// Perform a depth-first traversal of the view-backing tree from this node.
        func traverse(visitor: (NativeViewController) -> Void) {
            visitor(self)
            for (_, child) in children {
                child.traverse(visitor: visitor)
            }
        }
    }
}

extension BlueprintView.NativeViewController {

    /// A context value passed to the ``BlueprintView/NativeViewController`` instance as the view tree is updated by blueprint.
    /// Contains information relevant to the correct construction and management of the view tree.
    struct UpdateContext {

        /// If appearance transitions are enabled for insertions and removals.
        var appearanceTransitionsEnabled: Bool

        /// True if the hosting view is in the view hierarchy
        var viewIsVisible: Bool

        /// Returns a copy of the update context, modified by the changes provided.
        func modified(_ modify: (inout Self) -> Void) -> Self {
            var modified = self
            modify(&modified)
            return modified
        }
    }

    /// The result of a native view update, including all child updates.
    struct UpdateResult {
        /// The lifecycle callbacks accumulated during the view update.
        var lifecycleCallbacks: [LifecycleCallback] = []

        /// Merges another update result (such as from a child) into this result.
        mutating func merge(_ other: UpdateResult) {
            lifecycleCallbacks += other.lifecycleCallbacks
        }
    }
}
