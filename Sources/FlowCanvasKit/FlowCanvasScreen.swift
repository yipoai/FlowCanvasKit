#if canImport(UIKit)
import SwiftUI
import UIKit

public struct FlowCanvasScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemColorScheme

    private let graph: FlowCanvasGraph
    private let style: FlowCanvasStyle
    private let hooks: FlowPhoneViewportHooks
    private let launchOptions: FlowCanvasLaunchOptions
    private let onClose: (() -> Void)?
    private let makeScreen: @MainActor (FlowCanvasNode, @escaping @MainActor (String) -> Void) -> UIViewController
    private let makeStageRootView: (@MainActor (FlowTransitionStageRequest) -> AnyView)?

    @State private var appearanceOverride: ColorScheme?
    @State private var zoomScale: CGFloat = 0.28
    @State private var activeLaneID: String?
    @State private var zoomCommand: FlowCanvasViewController.ZoomCommand
    @State private var zoomCommandID = UUID()
    @State private var focusedNodeID: String?
    @State private var showsTransitionDock = false
    @State private var selectedPresetID: String
    @State private var playTriggerID = UUID()

    public init(
        graph: FlowCanvasGraph,
        style: FlowCanvasStyle = .standard,
        hooks: FlowPhoneViewportHooks = .standard,
        launchOptions: FlowCanvasLaunchOptions = FlowCanvasLaunchOptions(),
        onClose: (() -> Void)? = nil,
        makeScreen: @escaping @MainActor (FlowCanvasNode, @escaping @MainActor (String) -> Void) -> UIViewController,
        makeStageRootView: (@MainActor (FlowTransitionStageRequest) -> AnyView)? = nil
    ) {
        self.graph = graph
        self.style = style
        self.hooks = hooks
        self.launchOptions = launchOptions
        self.onClose = onClose
        self.makeScreen = makeScreen
        self.makeStageRootView = makeStageRootView

        let initialLane = launchOptions.requestedInitialLaneID(defaultLaneID: graph.defaultInitialLaneID)
        _activeLaneID = State(initialValue: initialLane)
        _zoomCommand = State(initialValue: initialLane.map { .fitLane($0) } ?? .fitAll)
        _selectedPresetID = State(initialValue: graph.presets.first?.id ?? "")
    }

    private var effectiveColorScheme: ColorScheme {
        appearanceOverride ?? systemColorScheme
    }

    private var effectiveInterfaceStyle: UIUserInterfaceStyle {
        effectiveColorScheme == .dark ? .dark : .light
    }

    private var accentColor: Color { Color(uiColor: style.accentColor) }
    private var primaryColor: Color { Color(uiColor: style.primaryText) }
    private var secondaryColor: Color { Color(uiColor: style.secondaryText) }
    private var cardSurfaceColor: Color { Color(uiColor: style.cardSurface) }
    private var borderColor: Color { Color(uiColor: style.borderColor) }

    public var body: some View {
        ZStack {
            FlowCanvasRepresentable(
                graph: graph,
                style: style,
                hooks: hooks,
                launchOptions: launchOptions,
                initialLaneID: activeLaneID,
                showsTransitionDock: showsTransitionDock,
                interfaceStyle: effectiveInterfaceStyle,
                zoomCommand: zoomCommand,
                zoomCommandID: zoomCommandID,
                makeScreen: makeScreen,
                onZoomChanged: { zoomScale = $0 },
                onActiveLaneChanged: { activeLaneID = $0 },
                onSelectEdgePreset: { presetID in
                    guard makeStageRootView != nil else { return }
                    selectedPresetID = presetID
                    withAnimation(.spring(duration: 0.35, bounce: 0.08)) {
                        showsTransitionDock = true
                    }
                    playTriggerID = UUID()
                },
                onFocusedNodeChanged: { focusedNodeID = $0 }
            )
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            topToolbar
                .padding(.horizontal, 20)
                .padding(.top, 8)
        }
        .overlay(alignment: .trailing) {
            if showsTransitionDock, let makeStageRootView {
                FlowTransitionStageDock(
                    presets: graph.presets,
                    style: style,
                    hooks: hooks,
                    interfaceStyle: effectiveInterfaceStyle,
                    selectedPresetID: $selectedPresetID,
                    playTriggerID: $playTriggerID,
                    onCloseDock: {
                        withAnimation(.spring(duration: 0.35, bounce: 0.08)) {
                            showsTransitionDock = false
                        }
                    },
                    makeStageRootView: makeStageRootView
                )
                .padding(.top, 68)
                .padding(.bottom, 16)
                .padding(.trailing, 16)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let focusedNodeID, let node = graph.nodes.first(where: { $0.id == focusedNodeID }) {
                activeNodeBanner(node)
                    .padding(.leading, 20)
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .environment(\.colorScheme, effectiveColorScheme)
        .preferredColorScheme(effectiveColorScheme)
        .statusBarHidden(true)
    }

    private var topToolbar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                Button {
                    if let onClose {
                        onClose()
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(primaryColor)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("flowCanvas.close")

                Divider().frame(height: 18)

                HStack(spacing: 5) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .foregroundStyle(accentColor)
                    Text(verbatim: "\(graph.title) (\(graph.nodes.count) 屏)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(primaryColor)
                }

                Divider().frame(height: 18)

                laneChip(title: "全景 ⌘0", isSelected: activeLaneID == nil) {
                    activeLaneID = nil
                    zoomCommand = .fitAll
                    zoomCommandID = UUID()
                }
                ForEach(graph.lanes) { lane in
                    laneChip(title: lane.shortTitle, isSelected: activeLaneID == lane.id) {
                        activeLaneID = lane.id
                        zoomCommand = .fitLane(lane.id)
                        zoomCommandID = UUID()
                    }
                }

                Divider().frame(height: 18)

                HStack(spacing: 2) {
                    Button {
                        zoomCommand = .stepOut
                        zoomCommandID = UUID()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(primaryColor)
                            .frame(width: 26, height: 28)
                    }
                    .buttonStyle(.plain)

                    Text(verbatim: "\(Int((zoomScale * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(secondaryColor)
                        .frame(minWidth: 42)

                    Button {
                        zoomCommand = .stepIn
                        zoomCommandID = UUID()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(primaryColor)
                            .frame(width: 26, height: 28)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)
                .background(cardSurfaceColor, in: Capsule())

                Button {
                    appearanceOverride = effectiveColorScheme == .dark ? .light : .dark
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: effectiveColorScheme == .dark ? "moon.fill" : "sun.max.fill")
                        Text(verbatim: effectiveColorScheme == .dark ? "深色" : "浅色")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(primaryColor)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(cardSurfaceColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("flowCanvas.appearance")

                if makeStageRootView != nil {
                    Button {
                        withAnimation(.spring(duration: 0.35, bounce: 0.08)) {
                            showsTransitionDock.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "film.stack")
                            Text(verbatim: showsTransitionDock ? "收起演练台" : "衔接演练台")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(showsTransitionDock ? .white : primaryColor)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(
                            showsTransitionDock ? accentColor : cardSurfaceColor,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("flowCanvas.stageToggle")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 46)
        }
        .scrollIndicators(.hidden)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(borderColor.opacity(0.5), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
    }

    private func laneChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? .white : primaryColor)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(isSelected ? accentColor : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func activeNodeBanner(_ node: FlowCanvasNode) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(accentColor)
                .frame(width: 8, height: 8)
            Text(verbatim: "正在操作「\(node.badge) \(node.title)」· 点空白画布恢复全局平移缩放")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(primaryColor)
        }
        .padding(.horizontal, 16)
        .frame(height: 36)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(accentColor.opacity(0.5), lineWidth: 1)
        }
    }
}

private struct FlowCanvasRepresentable: UIViewControllerRepresentable {
    let graph: FlowCanvasGraph
    let style: FlowCanvasStyle
    let hooks: FlowPhoneViewportHooks
    let launchOptions: FlowCanvasLaunchOptions
    let initialLaneID: String?
    let showsTransitionDock: Bool
    let interfaceStyle: UIUserInterfaceStyle
    let zoomCommand: FlowCanvasViewController.ZoomCommand
    let zoomCommandID: UUID
    let makeScreen: @MainActor (FlowCanvasNode, @escaping @MainActor (String) -> Void) -> UIViewController
    let onZoomChanged: (CGFloat) -> Void
    let onActiveLaneChanged: (String?) -> Void
    let onSelectEdgePreset: (String) -> Void
    let onFocusedNodeChanged: (String?) -> Void

    func makeUIViewController(context _: Context) -> FlowCanvasViewController {
        let controller = FlowCanvasViewController(
            graph: graph,
            style: style,
            hooks: hooks,
            launchOptions: launchOptions,
            initialLaneID: initialLaneID,
            makeScreen: makeScreen,
            onZoomChanged: onZoomChanged,
            onActiveLaneChanged: onActiveLaneChanged,
            onSelectEdgePreset: onSelectEdgePreset,
            onFocusedNodeChanged: onFocusedNodeChanged
        )
        controller.trailingOccludedWidth = showsTransitionDock ? 402 : 0
        controller.applyAppearanceOverride(interfaceStyle)
        return controller
    }

    func updateUIViewController(_ controller: FlowCanvasViewController, context _: Context) {
        controller.trailingOccludedWidth = showsTransitionDock ? 402 : 0
        controller.applyAppearanceOverride(interfaceStyle)
        controller.executeCommand(zoomCommand, id: zoomCommandID)
    }
}
#endif
