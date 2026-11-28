#if canImport(UIKit)
import SwiftUI
import UIKit

public enum FlowScreenNavigation: Sendable, Equatable {
    case none
    case pushed(title: String? = nil, hidesNavigationBar: Bool = false)
}

@MainActor
public struct FlowScreenContext {
    public let node: FlowCanvasNode
    public let viewportViewBox: FlowWeakViewBox
    public let triggerPreset: @MainActor (String) -> Void

    public init(
        node: FlowCanvasNode,
        viewportViewBox: FlowWeakViewBox,
        triggerPreset: @escaping @MainActor (String) -> Void
    ) {
        self.node = node
        self.viewportViewBox = viewportViewBox
        self.triggerPreset = triggerPreset
    }

    public func captureViewportSnapshot() -> Image? {
        guard let view = viewportViewBox.view else { return nil }
        return FlowViewportSnapshotter.captureImage(view)
    }
}

@MainActor
public struct FlowScreen {
    public let id: String
    public var badge: String?
    public var title: String
    public var subtitle: String
    public var viewportSize: CGSize
    public var navigation: FlowScreenNavigation
    public var explicitOrigin: CGPoint?
    public var explicitGrid: FlowGridPosition?
    public var outgoingEdges: [FlowEdgeDraft]

    enum ContentBuilder {
        case swiftUI(@MainActor (FlowScreenContext) -> AnyView)
        case uiKit(@MainActor (FlowScreenContext) -> UIViewController)
    }

    let contentBuilder: ContentBuilder

    public init<Content: View>(
        _ id: String,
        badge: String? = nil,
        title: String,
        subtitle: String = "",
        viewportSize: CGSize = FlowCanvasNode.defaultViewportSize,
        navigation: FlowScreenNavigation = .none,
        @ViewBuilder content: @escaping @MainActor () -> Content
    ) {
        self.id = id
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.viewportSize = viewportSize
        self.navigation = navigation
        self.explicitOrigin = nil
        self.explicitGrid = nil
        self.outgoingEdges = []
        self.contentBuilder = .swiftUI { _ in AnyView(content()) }
    }

    public init<Content: View>(
        _ id: String,
        badge: String? = nil,
        title: String,
        subtitle: String = "",
        viewportSize: CGSize = FlowCanvasNode.defaultViewportSize,
        navigation: FlowScreenNavigation = .none,
        @ViewBuilder contentWithContext: @escaping @MainActor (FlowScreenContext) -> Content
    ) {
        self.id = id
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.viewportSize = viewportSize
        self.navigation = navigation
        self.explicitOrigin = nil
        self.explicitGrid = nil
        self.outgoingEdges = []
        self.contentBuilder = .swiftUI { ctx in AnyView(contentWithContext(ctx)) }
    }

    public init(
        _ id: String,
        badge: String? = nil,
        title: String,
        subtitle: String = "",
        viewportSize: CGSize = FlowCanvasNode.defaultViewportSize,
        navigation: FlowScreenNavigation = .none,
        makeController: @escaping @MainActor (FlowScreenContext) -> UIViewController
    ) {
        self.id = id
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.viewportSize = viewportSize
        self.navigation = navigation
        self.explicitOrigin = nil
        self.explicitGrid = nil
        self.outgoingEdges = []
        self.contentBuilder = .uiKit(makeController)
    }

    public func connects(
        to targetScreenID: String,
        from fromSide: FlowAnchorSide = .trailing,
        to toSide: FlowAnchorSide = .leading,
        trigger: String,
        preset presetID: String = ""
    ) -> FlowScreen {
        var copy = self
        copy.outgoingEdges.append(
            FlowEdgeDraft(
                toScreenID: targetScreenID,
                fromSide: fromSide,
                toSide: toSide,
                trigger: trigger,
                presetID: presetID
            )
        )
        return copy
    }

    public func grid(column: Int, row: Int) -> FlowScreen {
        var copy = self
        copy.explicitGrid = FlowGridPosition(column: column, row: row)
        return copy
    }

    public func position(_ origin: CGPoint) -> FlowScreen {
        var copy = self
        copy.explicitOrigin = origin
        return copy
    }

    public func badge(_ value: String) -> FlowScreen {
        var copy = self
        copy.badge = value
        return copy
    }

    var layoutInput: FlowScreenLayoutInput {
        FlowScreenLayoutInput(
            id: id,
            badge: badge,
            title: title,
            subtitle: subtitle,
            viewportSize: viewportSize,
            explicitOrigin: explicitOrigin,
            explicitGrid: explicitGrid,
            outgoingEdges: outgoingEdges
        )
    }
}

@resultBuilder
@MainActor
public enum FlowScreenBuilder {
    public static func buildBlock(_ components: [FlowScreen]...) -> [FlowScreen] {
        components.flatMap { $0 }
    }

    public static func buildExpression(_ expression: FlowScreen) -> [FlowScreen] {
        [expression]
    }

    public static func buildExpression(_ expression: [FlowScreen]) -> [FlowScreen] {
        expression
    }

    public static func buildOptional(_ component: [FlowScreen]?) -> [FlowScreen] {
        component ?? []
    }

    public static func buildEither(first component: [FlowScreen]) -> [FlowScreen] {
        component
    }

    public static func buildEither(second component: [FlowScreen]) -> [FlowScreen] {
        component
    }

    public static func buildArray(_ components: [[FlowScreen]]) -> [FlowScreen] {
        components.flatMap { $0 }
    }
}

@MainActor
public struct FlowLane {
    public let id: String
    public var indexNumber: Int?
    public var shortTitle: String?
    public var title: String
    public var subtitle: String
    public var explicitHeaderOrigin: CGPoint?
    public var screens: [FlowScreen]

    public init(
        _ id: String,
        indexNumber: Int? = nil,
        shortTitle: String? = nil,
        title: String,
        subtitle: String = "",
        headerOrigin: CGPoint? = nil,
        @FlowScreenBuilder screens: () -> [FlowScreen]
    ) {
        self.id = id
        self.indexNumber = indexNumber
        self.shortTitle = shortTitle
        self.title = title
        self.subtitle = subtitle
        self.explicitHeaderOrigin = headerOrigin
        self.screens = screens()
    }

    var layoutInput: FlowLaneLayoutInput {
        FlowLaneLayoutInput(
            id: id,
            indexNumber: indexNumber,
            shortTitle: shortTitle,
            title: title,
            subtitle: subtitle,
            explicitHeaderOrigin: explicitHeaderOrigin,
            screens: screens.map(\.layoutInput)
        )
    }
}

@resultBuilder
@MainActor
public enum FlowLaneBuilder {
    public static func buildBlock(_ components: [FlowLane]...) -> [FlowLane] {
        components.flatMap { $0 }
    }

    public static func buildExpression(_ expression: FlowLane) -> [FlowLane] {
        [expression]
    }

    public static func buildExpression(_ expression: [FlowLane]) -> [FlowLane] {
        expression
    }

    public static func buildOptional(_ component: [FlowLane]?) -> [FlowLane] {
        component ?? []
    }

    public static func buildEither(first component: [FlowLane]) -> [FlowLane] {
        component
    }

    public static func buildEither(second component: [FlowLane]) -> [FlowLane] {
        component
    }

    public static func buildArray(_ components: [[FlowLane]]) -> [FlowLane] {
        components.flatMap { $0 }
    }
}

@MainActor
public struct FlowCanvasDefinition {
    public var title: String
    public var defaultInitialLaneID: String?
    public var style: FlowCanvasStyle
    public var hooks: FlowPhoneViewportHooks
    public var launchOptions: FlowCanvasLaunchOptions
    public var metrics: FlowLayoutMetrics
    public var loadingTitle: String
    public var presets: [FlowTransitionPreset]
    public var lanes: [FlowLane]
    public var prepare: (@MainActor () async -> Void)?
    public var cleanup: (@MainActor () -> Void)?
    public var decorateView: (@MainActor (AnyView, FlowScreenContext) -> AnyView)?
    public var makeStageRootView: (@MainActor (FlowTransitionStageRequest) -> AnyView)?

    public init(
        title: String = "App Flow",
        defaultInitialLaneID: String? = nil,
        style: FlowCanvasStyle = .standard,
        hooks: FlowPhoneViewportHooks = .standard,
        launchOptions: FlowCanvasLaunchOptions = FlowCanvasLaunchOptions(),
        metrics: FlowLayoutMetrics = .standard,
        loadingTitle: String = "正在装载全量界面画布…",
        presets: [FlowTransitionPreset] = [],
        prepare: (@MainActor () async -> Void)? = nil,
        cleanup: (@MainActor () -> Void)? = nil,
        decorateView: (@MainActor (AnyView, FlowScreenContext) -> AnyView)? = nil,
        makeStageRootView: (@MainActor (FlowTransitionStageRequest) -> AnyView)? = nil,
        @FlowLaneBuilder lanes: () -> [FlowLane]
    ) {
        let builtLanes = lanes()
        self.title = title
        self.defaultInitialLaneID = defaultInitialLaneID
        self.style = style
        self.hooks = hooks
        self.launchOptions = launchOptions
        self.metrics = metrics
        self.loadingTitle = loadingTitle
        self.presets = presets
        self.lanes = builtLanes
        self.prepare = prepare
        self.cleanup = cleanup
        self.decorateView = decorateView
        self.makeStageRootView = makeStageRootView
    }

    public func buildGraph() -> FlowCanvasGraph {
        FlowAutoLayout.buildGraph(
            title: title,
            lanes: lanes.map(\.layoutInput),
            presets: presets,
            defaultInitialLaneID: defaultInitialLaneID,
            metrics: metrics
        )
    }

    public func makeViewController(
        for node: FlowCanvasNode,
        triggerPreset: @escaping @MainActor (String) -> Void
    ) -> UIViewController {
        let allScreens = lanes.flatMap(\.screens)
        guard let screen = allScreens.first(where: { $0.id == node.id }) else {
            return UIViewController()
        }

        let initialRect = CGRect(origin: .zero, size: node.viewportSize)
        let box = FlowWeakViewBox()
        let context = FlowScreenContext(
            node: node,
            viewportViewBox: box,
            triggerPreset: triggerPreset
        )

        let baseVC: UIViewController
        switch screen.contentBuilder {
        case let .swiftUI(buildView):
            let rawView = buildView(context)
            let finalView = decorateView?(rawView, context) ?? rawView
            let host = UIHostingController(rootView: finalView)
            host.view.frame = initialRect
            host.view.backgroundColor = style.viewportBackground
            baseVC = host

        case let .uiKit(buildController):
            let vc = buildController(context)
            vc.view.frame = initialRect
            baseVC = vc
        }

        switch screen.navigation {
        case .none:
            box.view = baseVC.view
            return baseVC

        case let .pushed(navTitle, hidesNavigationBar):
            if let navTitle {
                baseVC.navigationItem.title = navTitle
            }
            let nav = UINavigationController()
            box.view = nav.view
            nav.view.frame = initialRect
            nav.navigationBar.tintColor = style.primaryText
            nav.setNavigationBarHidden(hidesNavigationBar, animated: false)
            if !hidesNavigationBar, baseVC.navigationItem.leftBarButtonItem == nil {
                baseVC.navigationItem.leftBarButtonItem = UIBarButtonItem(
                    image: UIImage(systemName: "chevron.backward"),
                    primaryAction: UIAction { [weak nav] _ in
                        if let nav, nav.viewControllers.count > 1 {
                            nav.popViewController(animated: true)
                        }
                    }
                )
            }
            nav.setViewControllers([baseVC], animated: false)
            return nav
        }
    }
}

public struct FlowCanvasWorkbench: View {
    private let buildDefinition: @MainActor () -> FlowCanvasDefinition
    private let onClose: (() -> Void)?

    @State private var definition: FlowCanvasDefinition?
    @State private var graph: FlowCanvasGraph?
    @State private var isReady = false

    public init(
        definition: @autoclosure @escaping @MainActor () -> FlowCanvasDefinition,
        onClose: (() -> Void)? = nil
    ) {
        self.buildDefinition = definition
        self.onClose = onClose
    }

    public init(
        onClose: (() -> Void)? = nil,
        buildDefinition: @escaping @MainActor () -> FlowCanvasDefinition
    ) {
        self.buildDefinition = buildDefinition
        self.onClose = onClose
    }

    public var body: some View {
        ZStack {
            if isReady, let definition, let graph {
                FlowCanvasScreen(
                    graph: graph,
                    style: definition.style,
                    hooks: definition.hooks,
                    launchOptions: definition.launchOptions,
                    onClose: onClose,
                    makeScreen: { node, triggerPreset in
                        definition.makeViewController(for: node, triggerPreset: triggerPreset)
                    },
                    makeStageRootView: definition.makeStageRootView
                )
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(verbatim: definition?.loadingTitle ?? "正在装载全量界面画布…")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
            }
        }
        .task {
            guard !isReady else { return }
            let resolved = definition ?? buildDefinition()
            definition = resolved
            await resolved.prepare?()
            graph = resolved.buildGraph()
            isReady = true
        }
        .onDisappear {
            definition?.cleanup?()
        }
    }
}

private struct FlowCanvasLaunchRootModifier: ViewModifier {
    let launchOptions: FlowCanvasLaunchOptions
    let makeDefinition: @MainActor () -> FlowCanvasDefinition
    @State private var isDismissed = false

    func body(content: Content) -> some View {
        if !isDismissed && launchOptions.isRequested() {
            FlowCanvasWorkbench(onClose: { isDismissed = true }, buildDefinition: makeDefinition)
        } else {
            content
        }
    }
}

extension View {
    /// 一行接入：仅当启动参数包含 `--flow-canvas`（或自定义 `launchOptions`）时接管窗口渲染全量画布，正常启动零开销。
    public func flowCanvasLaunchRoot(
        launchOptions: FlowCanvasLaunchOptions = FlowCanvasLaunchOptions(),
        _ definition: @autoclosure @escaping @MainActor () -> FlowCanvasDefinition
    ) -> some View {
        modifier(FlowCanvasLaunchRootModifier(launchOptions: launchOptions, makeDefinition: definition))
    }
}

@MainActor
public enum FlowCanvasWindowInstaller {
    /// 纯 UIKit（`SceneDelegate`）项目一行接入：当检测到 `--flow-canvas` 时将 `window.rootViewController` 替换为画布工作台。
    @discardableResult
    public static func installIfRequested(
        in window: UIWindow,
        launchOptions: FlowCanvasLaunchOptions = FlowCanvasLaunchOptions(),
        fallbackRootViewController: @autoclosure @escaping @MainActor () -> UIViewController,
        definition: @autoclosure @escaping @MainActor () -> FlowCanvasDefinition
    ) -> Bool {
        guard launchOptions.isRequested() else { return false }
        let host = UIHostingController(
            rootView: FlowCanvasWorkbench(
                onClose: { [weak window] in
                    window?.rootViewController = fallbackRootViewController()
                },
                buildDefinition: definition
            )
        )
        window.rootViewController = host
        window.makeKeyAndVisible()
        return true
    }
}
#endif
