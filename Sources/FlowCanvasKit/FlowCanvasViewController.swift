#if canImport(UIKit)
import UIKit

@MainActor
public final class FlowCanvasViewController: UIViewController, UIScrollViewDelegate {
    public enum ZoomCommand: Equatable, Sendable {
        case fitAll
        case fitLane(String)
        case focusNode(String)
        case stepIn
        case stepOut
    }

    private let graph: FlowCanvasGraph
    private let style: FlowCanvasStyle
    private let hooks: FlowPhoneViewportHooks
    private let launchOptions: FlowCanvasLaunchOptions
    private let initialLaneID: String?
    private let makeScreen: @MainActor (FlowCanvasNode, @escaping @MainActor (String) -> Void) -> UIViewController
    private let onZoomChanged: (CGFloat) -> Void
    private let onActiveLaneChanged: (String?) -> Void
    private let onSelectEdgePreset: (String) -> Void
    private let onFocusedNodeChanged: (String?) -> Void

    private let scrollView = UIScrollView()
    private let canvasView: FlowGridCanvasView
    private let wiresLayer = CAShapeLayer()
    private let arrowHeadsLayer = CAShapeLayer()

    private var laneHeaderViews: [UILabel] = []
    private var laneSubtitleViews: [UILabel] = []
    private var cardControllers: [String: FlowPhoneCardController] = [:]
    private var edgeButtons: [(edge: FlowCanvasEdge, button: UIButton)] = []
    private var focusedNodeID: String?
    private var didPerformInitialFit = false
    private var lastCommandID: UUID?
    private var progressiveMountTask: Task<Void, Never>?
    private var savedWindowMinSize: CGSize?
    private var savedWindowMaxSize: CGSize?

    public var trailingOccludedWidth: CGFloat = 0

    public init(
        graph: FlowCanvasGraph,
        style: FlowCanvasStyle = .standard,
        hooks: FlowPhoneViewportHooks = .standard,
        launchOptions: FlowCanvasLaunchOptions = FlowCanvasLaunchOptions(),
        initialLaneID: String? = nil,
        makeScreen: @escaping @MainActor (FlowCanvasNode, @escaping @MainActor (String) -> Void) -> UIViewController,
        onZoomChanged: @escaping (CGFloat) -> Void,
        onActiveLaneChanged: @escaping (String?) -> Void,
        onSelectEdgePreset: @escaping (String) -> Void,
        onFocusedNodeChanged: @escaping (String?) -> Void
    ) {
        self.graph = graph
        self.style = style
        self.hooks = hooks
        self.launchOptions = launchOptions
        self.initialLaneID = initialLaneID
        self.canvasView = FlowGridCanvasView(
            frame: CGRect(origin: .zero, size: graph.canvasSize),
            darkBackground: style.darkCanvasBackground,
            lightBackground: style.lightCanvasBackground
        )
        self.makeScreen = makeScreen
        self.onZoomChanged = onZoomChanged
        self.onActiveLaneChanged = onActiveLaneChanged
        self.onSelectEdgePreset = onSelectEdgePreset
        self.onFocusedNodeChanged = onFocusedNodeChanged
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public var canBecomeFirstResponder: Bool { true }

    override public var keyCommands: [UIKeyCommand]? {
        var commands = [
            UIKeyCommand(title: "Zoom In", action: #selector(zoomInShortcut), input: "=", modifierFlags: .command),
            UIKeyCommand(title: "Zoom In", action: #selector(zoomInShortcut), input: "+", modifierFlags: .command),
            UIKeyCommand(title: "Zoom Out", action: #selector(zoomOutShortcut), input: "-", modifierFlags: .command),
            UIKeyCommand(title: "Fit All", action: #selector(fitAllShortcut), input: "0", modifierFlags: .command),
        ]
        for lane in graph.lanes where (1...9).contains(lane.indexNumber) {
            commands.append(
                UIKeyCommand(
                    title: lane.shortTitle,
                    image: nil,
                    action: #selector(fitLaneShortcut(_:)),
                    input: "\(lane.indexNumber)",
                    modifierFlags: .command,
                    propertyList: lane.id
                )
            )
        }
        return commands
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        setupScrollView()
        setupLaneHeaders()
        setupWires()
        setupPhoneNodes()
        setupEdgeButtons()

        let canvasTap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap(_:)))
        canvasTap.cancelsTouchesInView = false
        canvasView.addGestureRecognizer(canvasTap)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyThemeColors()
        }
        applyThemeColors()
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        if let restrictions = view.window?.windowScene?.sizeRestrictions {
            if savedWindowMinSize == nil {
                savedWindowMinSize = restrictions.minimumSize
                savedWindowMaxSize = restrictions.maximumSize
            }
            restrictions.minimumSize = CGSize(width: 1180, height: 780)
            restrictions.maximumSize = CGSize(width: 6400, height: 4200)
        }
        startProgressiveMount()
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        progressiveMountTask?.cancel()
        if let restrictions = view.window?.windowScene?.sizeRestrictions,
           let minSize = savedWindowMinSize,
           let maxSize = savedWindowMaxSize {
            restrictions.minimumSize = minSize
            restrictions.maximumSize = maxSize
        }
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.frame = view.bounds
        updateCenteringInsets()
        if !didPerformInitialFit, view.bounds.width > 100, view.bounds.height > 100 {
            didPerformInitialFit = true
            zoom(to: graph.boundingRect(forLaneID: initialLaneID), animated: false)
            mountCurrentlyVisibleCards()
        }
    }

    public func applyAppearanceOverride(_ style: UIUserInterfaceStyle) {
        guard overrideUserInterfaceStyle != style else { return }
        overrideUserInterfaceStyle = style
        applyThemeColors()
    }

    public func executeCommand(_ command: ZoomCommand, id: UUID) {
        guard lastCommandID != id else { return }
        lastCommandID = id
        switch command {
        case .fitAll:
            setFocusedNode(nil)
            zoom(to: graph.boundingRect(forLaneID: nil), animated: true)
        case let .fitLane(laneID):
            setFocusedNode(nil)
            zoom(to: graph.boundingRect(forLaneID: laneID), animated: true)
        case let .focusNode(nodeID):
            guard let node = graph.nodes.first(where: { $0.id == nodeID }) else { return }
            setFocusedNode(nodeID)
            zoom(to: node.cardFrame.insetBy(dx: -70, dy: -70), animated: true)
        case .stepIn:
            stepZoom(factor: 1.25)
        case .stepOut:
            stepZoom(factor: 0.8)
        }
        mountCurrentlyVisibleCards()
    }

    public func setFocusedNode(_ nodeID: String?) {
        focusedNodeID = nodeID
        for (id, controller) in cardControllers {
            controller.setInteractive(id == nodeID)
        }
        onFocusedNodeChanged(nodeID)
    }

    public func toggleFocusedNode(_ nodeID: String) {
        setFocusedNode(focusedNodeID == nodeID ? nil : nodeID)
    }

    // MARK: - Progressive Mount

    private func visibleCanvasRect() -> CGRect {
        let scale = max(0.05, scrollView.zoomScale)
        return CGRect(
            x: scrollView.contentOffset.x / scale,
            y: scrollView.contentOffset.y / scale,
            width: scrollView.bounds.width / scale,
            height: scrollView.bounds.height / scale
        ).insetBy(dx: -500, dy: -500)
    }

    private func mountCurrentlyVisibleCards() {
        let visible = visibleCanvasRect()
        for node in graph.nodes where node.cardFrame.intersects(visible) {
            cardControllers[node.id]?.mountScreenIfNeeded()
        }
    }

    private func startProgressiveMount() {
        progressiveMountTask?.cancel()
        progressiveMountTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.mountCurrentlyVisibleCards()
            if let req = self.launchOptions.dumpNodeRequest() {
                self.cardControllers[req.nodeID]?.mountScreenIfNeeded()
                try? await Task.sleep(for: .milliseconds(2600))
                if let cardVC = self.cardControllers[req.nodeID] {
                    let renderer = UIGraphicsImageRenderer(size: cardVC.view.bounds.size)
                    let img = renderer.image { _ in
                        cardVC.view.drawHierarchy(in: cardVC.view.bounds, afterScreenUpdates: true)
                    }
                    if let png = img.pngData() {
                        let outURL = req.outputPath.hasPrefix("/")
                            ? URL.temporaryDirectory.appending(path: URL(fileURLWithPath: req.outputPath).lastPathComponent)
                            : URL.temporaryDirectory.appending(path: req.outputPath)
                        try? png.write(to: outURL, options: .atomic)
                    }
                }
            }
            guard Self.allowsBackgroundFullCanvasPrewarm else { return }
            var batch = 0
            for node in self.graph.nodes {
                guard !Task.isCancelled else { return }
                if let card = self.cardControllers[node.id], !card.isScreenMounted {
                    card.mountScreenIfNeeded()
                    batch += 1
                    if batch % 2 == 0 {
                        try? await Task.sleep(for: .milliseconds(35))
                    }
                }
            }
        }
    }

    private static var allowsBackgroundFullCanvasPrewarm: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return ProcessInfo.processInfo.isiOSAppOnMac
        #endif
    }

    // MARK: - Shortcuts

    @objc private func zoomInShortcut() { stepZoom(factor: 1.25) }
    @objc private func zoomOutShortcut() { stepZoom(factor: 0.8) }

    @objc private func fitAllShortcut() {
        setFocusedNode(nil)
        onActiveLaneChanged(nil)
        zoom(to: graph.boundingRect(forLaneID: nil), animated: true)
        mountCurrentlyVisibleCards()
    }

    @objc private func fitLaneShortcut(_ command: UIKeyCommand) {
        guard let laneID = command.propertyList as? String else { return }
        setFocusedNode(nil)
        onActiveLaneChanged(laneID)
        zoom(to: graph.boundingRect(forLaneID: laneID), animated: true)
        mountCurrentlyVisibleCards()
    }

    private func stepZoom(factor: CGFloat) {
        let viewport = scrollView.bounds.size
        guard viewport.width > 10, viewport.height > 10 else { return }
        let next = min(scrollView.maximumZoomScale, max(scrollView.minimumZoomScale, scrollView.zoomScale * factor))
        let centerInCanvas = CGPoint(
            x: (scrollView.contentOffset.x + viewport.width * 0.5) / max(0.01, scrollView.zoomScale),
            y: (scrollView.contentOffset.y + viewport.height * 0.5) / max(0.01, scrollView.zoomScale)
        )
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.scrollView.zoomScale = next
            self.updateCenteringInsets()
            let minOffsetX = -self.scrollView.contentInset.left
            let minOffsetY = -self.scrollView.contentInset.top
            let maxOffsetX = max(minOffsetX, self.scrollView.contentSize.width + self.scrollView.contentInset.right - viewport.width)
            let maxOffsetY = max(minOffsetY, self.scrollView.contentSize.height + self.scrollView.contentInset.bottom - viewport.height)
            let targetX = centerInCanvas.x * next - viewport.width * 0.5
            let targetY = centerInCanvas.y * next - viewport.height * 0.5
            self.scrollView.contentOffset = CGPoint(
                x: min(maxOffsetX, max(minOffsetX, targetX)),
                y: min(maxOffsetY, max(minOffsetY, targetY))
            )
        }
        onZoomChanged(next)
        mountCurrentlyVisibleCards()
    }

    // MARK: - Setup

    private func setupScrollView() {
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = self
        scrollView.minimumZoomScale = 0.055
        scrollView.maximumZoomScale = 1.35
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.alwaysBounceVertical = true
        scrollView.showsHorizontalScrollIndicator = true
        scrollView.showsVerticalScrollIndicator = true
        scrollView.delaysContentTouches = false
        scrollView.contentSize = graph.canvasSize
        view.addSubview(scrollView)
        scrollView.addSubview(canvasView)
    }

    private func setupLaneHeaders() {
        for lane in graph.lanes {
            let title = UILabel(frame: CGRect(x: lane.headerOrigin.x, y: lane.headerOrigin.y, width: 2200, height: 44))
            title.text = lane.title
            title.font = .systemFont(ofSize: 34, weight: .bold)
            canvasView.addSubview(title)
            laneHeaderViews.append(title)

            let sub = UILabel(frame: CGRect(x: lane.headerOrigin.x, y: lane.headerOrigin.y + 48, width: 2600, height: 28))
            sub.text = lane.subtitle
            sub.font = .systemFont(ofSize: 18, weight: .medium)
            canvasView.addSubview(sub)
            laneSubtitleViews.append(sub)
        }
    }

    private func setupWires() {
        wiresLayer.fillColor = UIColor.clear.cgColor
        wiresLayer.lineWidth = 3.0
        wiresLayer.lineCap = .round
        wiresLayer.lineDashPattern = [8, 6]
        canvasView.layer.addSublayer(wiresLayer)

        arrowHeadsLayer.lineWidth = 2.5
        arrowHeadsLayer.lineCap = .round
        arrowHeadsLayer.lineJoin = .round
        canvasView.layer.addSublayer(arrowHeadsLayer)

        rebuildWirePaths()
    }

    private func setupPhoneNodes() {
        let edgesByFrom = Dictionary(grouping: graph.edges, by: \.fromNodeID)
        for node in graph.nodes {
            let primaryPresetID = edgesByFrom[node.id]?.first?.presetID
            let playPrimaryEdge: (@MainActor () -> Void)? = if let primaryPresetID {
                { [weak self] in self?.onSelectEdgePreset(primaryPresetID) }
            } else {
                nil
            }
            let cardVC = FlowPhoneCardController(
                node: node,
                style: style,
                hooks: hooks,
                makeScreen: { [weak self] currentNode in
                    guard let self else { return UIViewController() }
                    return self.makeScreen(currentNode) { [weak self] presetID in
                        self?.onSelectEdgePreset(presetID)
                    }
                },
                onActivateInteraction: { [weak self] id in
                    guard let self else { return }
                    self.hooks.triggerFeedback(.selection)
                    self.toggleFocusedNode(id)
                },
                onPlayPrimaryEdge: playPrimaryEdge
            )
            addChild(cardVC)
            cardVC.view.frame = node.cardFrame
            canvasView.addSubview(cardVC.view)
            cardVC.didMove(toParent: self)
            cardControllers[node.id] = cardVC
        }
    }

    private func setupEdgeButtons() {
        let nodesByID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        let presetsByID = Dictionary(uniqueKeysWithValues: graph.presets.map { ($0.id, $0) })
        for edge in graph.edges {
            guard let from = nodesByID[edge.fromNodeID], let to = nodesByID[edge.toNodeID] else { continue }
            let start = anchorPoint(for: from, side: edge.fromSide)
            let end = anchorPoint(for: to, side: edge.toSide)
            let midpoint = CGPoint(x: (start.x + end.x) * 0.5, y: (start.y + end.y) * 0.5)

            let button = UIButton(type: .system)
            var config = UIButton.Configuration.filled()
            config.title = edge.trigger
            config.subtitle = presetsByID[edge.presetID]?.shortActionLabel
            config.titleAlignment = .center
            config.cornerStyle = .capsule
            config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 14, bottom: 7, trailing: 14)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = .systemFont(ofSize: 12, weight: .semibold)
                return out
            }
            config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = .systemFont(ofSize: 11, weight: .bold)
                return out
            }
            button.configuration = config
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.hooks.triggerFeedback(.tap)
                self.onSelectEdgePreset(edge.presetID)
            }, for: .touchUpInside)
            button.sizeToFit()
            button.center = midpoint
            button.layer.shadowColor = UIColor.black.cgColor
            button.layer.shadowOpacity = 0.16
            button.layer.shadowRadius = 8
            button.layer.shadowOffset = CGSize(width: 0, height: 3)
            canvasView.addSubview(button)
            edgeButtons.append((edge, button))
        }
    }

    // MARK: - Geometry & Wires

    private func anchorPoint(for node: FlowCanvasNode, side: FlowAnchorSide) -> CGPoint {
        let rect = node.viewportFrameInCanvas.insetBy(dx: -8, dy: -8)
        switch side {
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .leading: return CGPoint(x: rect.minX, y: rect.midY)
        case .trailing: return CGPoint(x: rect.maxX, y: rect.midY)
        }
    }

    private func rebuildWirePaths() {
        let nodesByID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        let wirePath = UIBezierPath()
        let arrowPath = UIBezierPath()

        for edge in graph.edges {
            guard let from = nodesByID[edge.fromNodeID], let to = nodesByID[edge.toNodeID] else { continue }
            let start = anchorPoint(for: from, side: edge.fromSide)
            let end = anchorPoint(for: to, side: edge.toSide)

            let cp1: CGPoint
            let cp2: CGPoint
            switch (edge.fromSide, edge.toSide) {
            case (.trailing, .leading):
                let dx = max(60, abs(end.x - start.x) * 0.45)
                cp1 = CGPoint(x: start.x + dx, y: start.y)
                cp2 = CGPoint(x: end.x - dx, y: end.y)
            case (.leading, .trailing):
                let dx = max(60, abs(end.x - start.x) * 0.45)
                cp1 = CGPoint(x: start.x - dx, y: start.y)
                cp2 = CGPoint(x: end.x + dx, y: end.y)
            case (.top, .bottom):
                let dy = max(60, abs(end.y - start.y) * 0.45)
                cp1 = CGPoint(x: start.x, y: start.y - dy)
                cp2 = CGPoint(x: end.x, y: end.y + dy)
            default:
                let dy = max(60, abs(end.y - start.y) * 0.45)
                cp1 = CGPoint(x: start.x, y: start.y + dy)
                cp2 = CGPoint(x: end.x, y: end.y - dy)
            }

            wirePath.move(to: start)
            wirePath.addCurve(to: end, controlPoint1: cp1, controlPoint2: cp2)

            let angle = atan2(end.y - cp2.y, end.x - cp2.x)
            let arrowLength: CGFloat = 14
            let spread: CGFloat = .pi / 6
            let p1 = CGPoint(
                x: end.x - arrowLength * cos(angle - spread),
                y: end.y - arrowLength * sin(angle - spread)
            )
            let p2 = CGPoint(
                x: end.x - arrowLength * cos(angle + spread),
                y: end.y - arrowLength * sin(angle + spread)
            )
            arrowPath.move(to: p1)
            arrowPath.addLine(to: end)
            arrowPath.addLine(to: p2)
            arrowPath.close()
        }

        wiresLayer.path = wirePath.cgPath
        arrowHeadsLayer.path = arrowPath.cgPath
    }

    private func updateCenteringInsets() {
        let viewport = scrollView.bounds.size
        guard viewport.width > 10, viewport.height > 10 else { return }
        let topBarAllowance: CGFloat = 72
        let rightAllowance = min(trailingOccludedWidth, viewport.width * 0.48)
        let usableWidth = max(180, viewport.width - rightAllowance)
        let usableHeight = max(120, viewport.height - topBarAllowance)

        let leftPadding = max(40, (usableWidth - scrollView.contentSize.width) * 0.5)
        let topPadding = max(topBarAllowance, topBarAllowance + (usableHeight - scrollView.contentSize.height) * 0.5)
        scrollView.contentInset = UIEdgeInsets(
            top: topPadding,
            left: leftPadding,
            bottom: max(100, topPadding),
            right: max(rightAllowance + 60, leftPadding + rightAllowance)
        )
    }

    private func zoom(to targetRect: CGRect, animated: Bool) {
        let viewport = scrollView.bounds.size
        guard viewport.width > 10, viewport.height > 10 else { return }
        let topBarAllowance: CGFloat = 72
        let rightAllowance = min(trailingOccludedWidth, viewport.width * 0.48)
        let usableWidth = max(180, viewport.width - rightAllowance)
        let usableHeight = max(120, viewport.height - topBarAllowance)
        let scaleX = usableWidth / max(1, targetRect.width)
        let scaleY = usableHeight / max(1, targetRect.height)
        let clampedScale = min(scrollView.maximumZoomScale, max(scrollView.minimumZoomScale, min(scaleX, scaleY)))

        let applyBlock = {
            self.scrollView.zoomScale = clampedScale
            self.updateCenteringInsets()
            let visibleCenterInScreenX = usableWidth * 0.5
            let visibleCenterInScreenY = topBarAllowance + usableHeight * 0.5
            let targetOffsetX = targetRect.midX * clampedScale - visibleCenterInScreenX
            let targetOffsetY = targetRect.midY * clampedScale - visibleCenterInScreenY
            let minOffsetX = -self.scrollView.contentInset.left
            let minOffsetY = -self.scrollView.contentInset.top
            let maxOffsetX = max(minOffsetX, self.scrollView.contentSize.width + self.scrollView.contentInset.right - viewport.width)
            let maxOffsetY = max(minOffsetY, self.scrollView.contentSize.height + self.scrollView.contentInset.bottom - viewport.height)
            self.scrollView.contentOffset = CGPoint(
                x: min(maxOffsetX, max(minOffsetX, targetOffsetX)),
                y: min(maxOffsetY, max(minOffsetY, targetOffsetY))
            )
        }

        if animated {
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0) {
                applyBlock()
            }
        } else {
            applyBlock()
        }
        onZoomChanged(clampedScale)
    }

    @objc private func handleBackgroundTap(_ recognizer: UITapGestureRecognizer) {
        guard focusedNodeID != nil else { return }
        let point = recognizer.location(in: canvasView)
        let hitCard = cardControllers.values.contains { $0.view.frame.contains(point) }
        let hitButton = edgeButtons.contains { $0.button.frame.contains(point) }
        if !hitCard && !hitButton {
            setFocusedNode(nil)
        }
    }

    private func applyThemeColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let canvasBG = isDark ? style.darkCanvasBackground : style.lightCanvasBackground
        view.backgroundColor = canvasBG
        scrollView.backgroundColor = canvasBG
        canvasView.updateAppearance(isDark: isDark)

        let primary = style.primaryText.resolvedColor(with: traitCollection)
        let secondary = style.secondaryText.resolvedColor(with: traitCollection)
        let accent = style.accentColor.resolvedColor(with: traitCollection)
        let cardSurface = style.cardSurface.resolvedColor(with: traitCollection)

        for label in laneHeaderViews { label.textColor = primary }
        for label in laneSubtitleViews { label.textColor = secondary }

        let wireColor = accent.withAlphaComponent(isDark ? 0.72 : 0.62).cgColor
        wiresLayer.strokeColor = wireColor
        arrowHeadsLayer.strokeColor = wireColor
        arrowHeadsLayer.fillColor = wireColor

        for (_, button) in edgeButtons {
            button.configuration?.baseBackgroundColor = cardSurface
            button.configuration?.baseForegroundColor = primary
            button.layer.borderWidth = 1
            button.layer.borderColor = accent.withAlphaComponent(0.42).cgColor
            button.layer.cornerRadius = button.bounds.height * 0.5
        }
    }

    // MARK: - UIScrollViewDelegate

    public func viewForZooming(in _: UIScrollView) -> UIView? {
        canvasView
    }

    public func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateCenteringInsets()
        onZoomChanged(scrollView.zoomScale)
    }

    public func scrollViewDidEndDragging(_: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { mountCurrentlyVisibleCards() }
    }

    public func scrollViewDidEndDecelerating(_: UIScrollView) {
        mountCurrentlyVisibleCards()
    }
}

final class FlowGridCanvasView: UIView {
    private let darkBackground: UIColor
    private let lightBackground: UIColor

    init(frame: CGRect, darkBackground: UIColor, lightBackground: UIColor) {
        self.darkBackground = darkBackground
        self.lightBackground = lightBackground
        super.init(frame: frame)
        updateAppearance(isDark: false)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateAppearance(isDark: Bool) {
        let step: CGFloat = 48
        let bg = isDark ? darkBackground : lightBackground
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: step, height: step))
        let tile = renderer.image { ctx in
            bg.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: step, height: step))

            let dot = isDark
                ? UIColor(white: 1.0, alpha: 0.11)
                : UIColor(white: 0.0, alpha: 0.11)
            dot.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: step * 0.5 - 1.5, y: step * 0.5 - 1.5, width: 3, height: 3))
        }
        backgroundColor = UIColor(patternImage: tile)
    }
}
#endif
