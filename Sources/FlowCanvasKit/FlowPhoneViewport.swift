#if canImport(UIKit)
import SwiftUI
import UIKit

public enum FlowCanvasFeedback: Sendable {
    case selection
    case tap
}

public struct FlowCanvasStyle: @unchecked Sendable {
    public var accentColor: UIColor
    public var darkCanvasBackground: UIColor
    public var lightCanvasBackground: UIColor
    public var primaryText: UIColor
    public var secondaryText: UIColor
    public var cardSurface: UIColor
    public var borderColor: UIColor
    public var viewportBackground: UIColor

    public init(
        accentColor: UIColor = .systemIndigo,
        darkCanvasBackground: UIColor = UIColor(red: 0.06, green: 0.06, blue: 0.07, alpha: 1),
        lightCanvasBackground: UIColor = UIColor(red: 0.94, green: 0.93, blue: 0.91, alpha: 1),
        primaryText: UIColor = .label,
        secondaryText: UIColor = .secondaryLabel,
        cardSurface: UIColor = .secondarySystemBackground,
        borderColor: UIColor = .separator,
        viewportBackground: UIColor = .systemBackground
    ) {
        self.accentColor = accentColor
        self.darkCanvasBackground = darkCanvasBackground
        self.lightCanvasBackground = lightCanvasBackground
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.cardSurface = cardSurface
        self.borderColor = borderColor
        self.viewportBackground = viewportBackground
    }

    public static let standard = FlowCanvasStyle()
}

public struct FlowPhoneViewportHooks: @unchecked Sendable {
    public var topSafeAreaInset: CGFloat
    public var bottomSafeAreaInset: CGFloat
    public var makeStageContainerController: @MainActor () -> UIViewController
    public var onPauseStateChanged: @MainActor (_ stageController: UIViewController, _ embeddedController: UIViewController?, _ isPaused: Bool) -> Void
    public var onFeedback: (@MainActor (FlowCanvasFeedback) -> Void)?

    public init(
        topSafeAreaInset: CGFloat = 59,
        bottomSafeAreaInset: CGFloat = 34,
        makeStageContainerController: @escaping @MainActor () -> UIViewController = { UIViewController() },
        onPauseStateChanged: @escaping @MainActor (_ stageController: UIViewController, _ embeddedController: UIViewController?, _ isPaused: Bool) -> Void = { _, _, _ in },
        onFeedback: (@MainActor (FlowCanvasFeedback) -> Void)? = nil
    ) {
        self.topSafeAreaInset = topSafeAreaInset
        self.bottomSafeAreaInset = bottomSafeAreaInset
        self.makeStageContainerController = makeStageContainerController
        self.onPauseStateChanged = onPauseStateChanged
        self.onFeedback = onFeedback
    }

    public static let standard = FlowPhoneViewportHooks()

    @MainActor
    func triggerFeedback(_ kind: FlowCanvasFeedback) {
        if let onFeedback {
            onFeedback(kind)
            return
        }
        switch kind {
        case .selection:
            UISelectionFeedbackGenerator().selectionChanged()
        case .tap:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

@MainActor
public final class FlowWeakViewBox {
    public let id = UUID()
    public weak var view: UIView?

    public init(view: UIView? = nil) {
        self.view = view
    }
}

public enum FlowViewportSnapshotter {
    @MainActor
    public static func captureUIImage(_ view: UIView) -> UIImage? {
        let bounds = view.bounds
        guard bounds.width > 1, bounds.height > 1 else {
            return nil
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = view.window?.screen.scale ?? view.traitCollection.displayScale
        if format.scale <= 0 {
            format.scale = 2
        }
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: bounds.size, format: format)
        return renderer.image { context in
            UIColor.black.setFill()
            context.fill(bounds)
            if !view.drawHierarchy(in: bounds, afterScreenUpdates: false) {
                view.layer.render(in: context.cgContext)
            }
        }
    }

    @MainActor
    public static func captureImage(_ view: UIView) -> Image? {
        guard let uiImage = captureUIImage(view) else { return nil }
        return Image(uiImage: uiImage)
    }
}

@MainActor
public final class FlowPhoneViewportContainer: UIViewController {
    private let hooks: FlowPhoneViewportHooks
    private let stageController: UIViewController
    private weak var embeddedChild: UIViewController?

    public init(hooks: FlowPhoneViewportHooks = .standard) {
        self.hooks = hooks
        self.stageController = hooks.makeStageContainerController()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        definesPresentationContext = true
        traitOverrides.horizontalSizeClass = .compact
        traitOverrides.verticalSizeClass = .regular

        stageController.definesPresentationContext = true
        stageController.traitOverrides.horizontalSizeClass = .compact
        stageController.traitOverrides.verticalSizeClass = .regular
        addChild(stageController)
        stageController.view.frame = view.bounds
        stageController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stageController.view.backgroundColor = .clear
        view.addSubview(stageController.view)
        stageController.didMove(toParent: self)
        syncSafeAreaCompensation()
    }

    public func embed(_ child: UIViewController) {
        loadViewIfNeeded()
        embeddedChild = child
        child.traitOverrides.horizontalSizeClass = .compact
        child.traitOverrides.verticalSizeClass = .regular
        stageController.addChild(child)
        child.view.frame = stageController.view.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stageController.view.addSubview(child.view)
        child.didMove(toParent: stageController)
        syncSafeAreaCompensation()
    }

    public func setVisualsPaused(_ paused: Bool) {
        hooks.onPauseStateChanged(stageController, embeddedChild, paused)
    }

    override public func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        syncSafeAreaCompensation()
    }

    private func syncSafeAreaCompensation() {
        let inherited = view.safeAreaInsets
        stageController.additionalSafeAreaInsets = UIEdgeInsets(
            top: max(0, hooks.topSafeAreaInset - inherited.top),
            left: 0,
            bottom: max(0, hooks.bottomSafeAreaInset - inherited.bottom),
            right: 0
        )
    }
}

@MainActor
public final class FlowPhoneChromeOverlay: UIView {
    private let timeLabel = UILabel()
    private let statusStack = UIStackView()
    private let dynamicIsland = UIView()
    private let homeIndicator = UIView()

    override public init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false

        timeLabel.text = "9:41"
        timeLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        addSubview(timeLabel)

        dynamicIsland.backgroundColor = .black
        dynamicIsland.layer.cornerRadius = 18
        dynamicIsland.layer.cornerCurve = .continuous
        addSubview(dynamicIsland)

        statusStack.axis = .horizontal
        statusStack.spacing = 5
        statusStack.alignment = .center
        let config = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        for name in ["cellularbars", "wifi", "battery.100"] {
            let imageView = UIImageView(image: UIImage(systemName: name, withConfiguration: config))
            statusStack.addArrangedSubview(imageView)
        }
        addSubview(statusStack)

        homeIndicator.layer.cornerRadius = 2.5
        homeIndicator.layer.cornerCurve = .continuous
        addSubview(homeIndicator)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyColors()
        }
        applyColors()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        dynamicIsland.frame = CGRect(x: (width - 124) / 2, y: 11, width: 124, height: 36)
        timeLabel.frame = CGRect(x: 32, y: 18, width: 54, height: 20)
        statusStack.frame = CGRect(x: width - 92, y: 19, width: 64, height: 18)
        homeIndicator.frame = CGRect(x: (width - 138) / 2, y: bounds.height - 13, width: 138, height: 5)
    }

    private func applyColors() {
        let fg: UIColor = traitCollection.userInterfaceStyle == .dark ? .white : .black
        timeLabel.textColor = fg.withAlphaComponent(0.86)
        statusStack.tintColor = fg.withAlphaComponent(0.86)
        homeIndicator.backgroundColor = fg.withAlphaComponent(0.32)
    }
}

@MainActor
public final class FlowPhoneCardController: UIViewController {
    public let node: FlowCanvasNode
    private let style: FlowCanvasStyle
    private let hooks: FlowPhoneViewportHooks
    private let makeScreen: @MainActor (FlowCanvasNode) -> UIViewController
    private let onActivateInteraction: @MainActor (String) -> Void
    private let onPlayPrimaryEdge: (@MainActor () -> Void)?

    private var screenController: UIViewController?
    public private(set) var isScreenMounted = false

    private let headerView = UIView()
    private let badgeLabel = UILabel()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let interactButton = UIButton(type: .system)

    private let bezelView = UIView()
    private let viewportContainer: FlowPhoneViewportContainer
    private let placeholderLabel = UILabel()
    private let chromeOverlay = FlowPhoneChromeOverlay()
    private let shieldControl = UIControl()

    public private(set) var isInteractive = false

    public init(
        node: FlowCanvasNode,
        style: FlowCanvasStyle,
        hooks: FlowPhoneViewportHooks,
        makeScreen: @escaping @MainActor (FlowCanvasNode) -> UIViewController,
        onActivateInteraction: @escaping @MainActor (String) -> Void,
        onPlayPrimaryEdge: (@MainActor () -> Void)?
    ) {
        self.node = node
        self.style = style
        self.hooks = hooks
        self.viewportContainer = FlowPhoneViewportContainer(hooks: hooks)
        self.makeScreen = makeScreen
        self.onActivateInteraction = onActivateInteraction
        self.onPlayPrimaryEdge = onPlayPrimaryEdge
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        setupHeader()
        setupPhoneFrame()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyStyling()
        }
        setInteractive(false)
        applyStyling()
    }

    public func mountScreenIfNeeded() {
        guard !isScreenMounted else { return }
        isScreenMounted = true
        placeholderLabel.removeFromSuperview()
        let vc = makeScreen(node)
        screenController = vc
        vc.view.isUserInteractionEnabled = isInteractive
        viewportContainer.embed(vc)
        viewportContainer.setVisualsPaused(!isInteractive)
        view.bringSubviewToFront(chromeOverlay)
        view.bringSubviewToFront(shieldControl)
    }

    public func setInteractive(_ interactive: Bool) {
        if interactive {
            mountScreenIfNeeded()
        }
        isInteractive = interactive
        shieldControl.isHidden = interactive
        screenController?.view.isUserInteractionEnabled = interactive
        viewportContainer.setVisualsPaused(!interactive)
        updateInteractButton()
        applyStyling()
    }

    private func setupHeader() {
        headerView.frame = CGRect(
            x: node.cardPadding,
            y: 4,
            width: node.viewportSize.width,
            height: node.headerHeight - 6
        )
        headerView.autoresizingMask = []
        view.addSubview(headerView)

        badgeLabel.text = node.badge
        badgeLabel.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 6
        badgeLabel.layer.cornerCurve = .continuous
        badgeLabel.layer.masksToBounds = true

        titleLabel.text = node.title
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)

        subtitleLabel.text = node.subtitle
        subtitleLabel.font = .systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.lineBreakMode = .byTruncatingTail

        interactButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onActivateInteraction(self.node.id)
        }, for: .touchUpInside)
        interactButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        interactButton.layer.cornerRadius = 14
        interactButton.layer.cornerCurve = .continuous

        badgeLabel.frame = CGRect(x: 0, y: 4, width: 52, height: 22)
        interactButton.frame = CGRect(x: headerView.bounds.width - 88, y: 10, width: 88, height: 28)
        let textX: CGFloat = 60
        let textWidth = max(80, interactButton.frame.minX - textX - 8)
        titleLabel.frame = CGRect(x: textX, y: 3, width: textWidth, height: 20)
        subtitleLabel.frame = CGRect(x: textX, y: 25, width: textWidth, height: 16)

        for sub in [badgeLabel, titleLabel, subtitleLabel, interactButton] {
            headerView.addSubview(sub)
        }
    }

    private func setupPhoneFrame() {
        let frame = CGRect(
            x: node.cardPadding,
            y: node.headerHeight + node.cardPadding,
            width: node.viewportSize.width,
            height: node.viewportSize.height
        )
        bezelView.frame = frame.insetBy(dx: -4, dy: -4)
        bezelView.autoresizingMask = []
        bezelView.layer.cornerRadius = 56
        bezelView.layer.cornerCurve = .continuous
        view.addSubview(bezelView)

        viewportContainer.view.autoresizingMask = []
        viewportContainer.view.frame = frame
        viewportContainer.view.layer.cornerRadius = 52
        viewportContainer.view.layer.cornerCurve = .continuous
        viewportContainer.view.layer.masksToBounds = true
        addChild(viewportContainer)
        view.addSubview(viewportContainer.view)
        viewportContainer.didMove(toParent: self)

        placeholderLabel.frame = viewportContainer.view.bounds
        placeholderLabel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        placeholderLabel.text = node.title
        placeholderLabel.font = .systemFont(ofSize: 16, weight: .medium)
        placeholderLabel.textAlignment = .center
        viewportContainer.view.addSubview(placeholderLabel)

        chromeOverlay.frame = frame
        chromeOverlay.autoresizingMask = []
        chromeOverlay.layer.cornerRadius = 52
        chromeOverlay.layer.cornerCurve = .continuous
        chromeOverlay.layer.masksToBounds = true
        chromeOverlay.isUserInteractionEnabled = false
        view.addSubview(chromeOverlay)

        shieldControl.frame = frame
        shieldControl.autoresizingMask = []
        shieldControl.layer.cornerRadius = 52
        shieldControl.layer.cornerCurve = .continuous
        shieldControl.backgroundColor = .clear
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleShieldSingleTap))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleShieldDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)
        shieldControl.addGestureRecognizer(singleTap)
        shieldControl.addGestureRecognizer(doubleTap)
        view.addSubview(shieldControl)
    }

    @objc private func handleShieldSingleTap() {
        onActivateInteraction(node.id)
    }

    @objc private func handleShieldDoubleTap() {
        onActivateInteraction(node.id)
        onPlayPrimaryEdge?()
    }

    private func updateInteractButton() {
        let title = isInteractive ? "● 交互中" : "👆 试交互"
        interactButton.setTitle(title, for: .normal)
    }

    private func applyStyling() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let accent = style.accentColor.resolvedColor(with: traitCollection)
        let primaryText = style.primaryText.resolvedColor(with: traitCollection)
        let secondaryText = style.secondaryText.resolvedColor(with: traitCollection)
        let bg = style.viewportBackground.resolvedColor(with: traitCollection)

        viewportContainer.view.backgroundColor = bg
        placeholderLabel.textColor = secondaryText
        titleLabel.textColor = primaryText
        subtitleLabel.textColor = secondaryText

        badgeLabel.backgroundColor = isInteractive
            ? accent
            : primaryText.withAlphaComponent(isDark ? 0.14 : 0.08)
        badgeLabel.textColor = isInteractive ? .white : primaryText

        interactButton.backgroundColor = isInteractive
            ? accent
            : primaryText.withAlphaComponent(isDark ? 0.12 : 0.07)
        interactButton.setTitleColor(isInteractive ? .white : primaryText, for: .normal)

        bezelView.backgroundColor = isDark
            ? UIColor(white: 0.16, alpha: 1)
            : UIColor(white: 0.86, alpha: 1)
        bezelView.layer.borderWidth = isInteractive ? 3 : 1
        bezelView.layer.borderColor = isInteractive
            ? accent.cgColor
            : primaryText.withAlphaComponent(isDark ? 0.22 : 0.14).cgColor
        bezelView.layer.shadowColor = UIColor.black.cgColor
        bezelView.layer.shadowOpacity = isDark ? 0.42 : 0.14
        bezelView.layer.shadowRadius = isInteractive ? 26 : 16
        bezelView.layer.shadowOffset = CGSize(width: 0, height: 10)
        bezelView.layer.shadowPath = UIBezierPath(roundedRect: bezelView.bounds, cornerRadius: 56).cgPath
        chromeOverlay.setNeedsDisplay()
    }
}
#endif
