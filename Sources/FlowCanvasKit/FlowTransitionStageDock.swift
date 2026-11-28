#if canImport(UIKit)
import QuartzCore
import SwiftUI
import UIKit

public struct FlowTransitionStageRequest {
    public let presetID: String
    public let playTriggerID: UUID
    public let clock: FlowStageClock
    public let viewportViewBox: FlowWeakViewBox

    public init(
        presetID: String,
        playTriggerID: UUID,
        clock: FlowStageClock,
        viewportViewBox: FlowWeakViewBox
    ) {
        self.presetID = presetID
        self.playTriggerID = playTriggerID
        self.clock = clock
        self.viewportViewBox = viewportViewBox
    }
}

public struct FlowTransitionStageDock: View {
    public enum AnimationSpeed: Float, CaseIterable, Identifiable, Sendable {
        case normal = 1.0
        case quarter = 0.25
        case tenth = 0.1

        public var id: Float { rawValue }

        public var label: String {
            switch self {
            case .normal: "1x 原速"
            case .quarter: "0.25x 慢放"
            case .tenth: "0.1x 逐帧"
            }
        }
    }

    let presets: [FlowTransitionPreset]
    let style: FlowCanvasStyle
    let hooks: FlowPhoneViewportHooks
    let viewportSize: CGSize
    let interfaceStyle: UIUserInterfaceStyle
    @Binding var selectedPresetID: String
    @Binding var playTriggerID: UUID
    let onCloseDock: () -> Void
    let makeStageRootView: @MainActor (FlowTransitionStageRequest) -> AnyView

    @State private var speed: AnimationSpeed = .normal

    public init(
        presets: [FlowTransitionPreset],
        style: FlowCanvasStyle = .standard,
        hooks: FlowPhoneViewportHooks = .standard,
        viewportSize: CGSize = FlowCanvasNode.defaultViewportSize,
        interfaceStyle: UIUserInterfaceStyle,
        selectedPresetID: Binding<String>,
        playTriggerID: Binding<UUID>,
        onCloseDock: @escaping () -> Void,
        makeStageRootView: @escaping @MainActor (FlowTransitionStageRequest) -> AnyView
    ) {
        self.presets = presets
        self.style = style
        self.hooks = hooks
        self.viewportSize = viewportSize
        self.interfaceStyle = interfaceStyle
        self._selectedPresetID = selectedPresetID
        self._playTriggerID = playTriggerID
        self.onCloseDock = onCloseDock
        self.makeStageRootView = makeStageRootView
    }

    private var accentColor: Color { Color(uiColor: style.accentColor) }
    private var primaryColor: Color { Color(uiColor: style.primaryText) }
    private var secondaryColor: Color { Color(uiColor: style.secondaryText) }
    private var cardSurfaceColor: Color { Color(uiColor: style.cardSurface) }
    private var borderColor: Color { Color(uiColor: style.borderColor) }

    private var currentPresetTitle: String {
        presets.first { $0.id == selectedPresetID }?.title ?? selectedPresetID
    }

    public var body: some View {
        VStack(spacing: 8) {
            dockHeader
            if !presets.isEmpty {
                presetPicker
            }
            speedAndReplayBar

            GeometryReader { proxy in
                let scale = min(
                    1.0,
                    min(
                        (proxy.size.width - 16) / max(1, viewportSize.width),
                        (proxy.size.height - 8) / max(1, viewportSize.height)
                    )
                )
                ZStack {
                    FlowLiveStageViewportRepresentable(
                        hooks: hooks,
                        viewportSize: viewportSize,
                        interfaceStyle: interfaceStyle,
                        presetID: selectedPresetID,
                        playTriggerID: playTriggerID,
                        layerSpeed: speed.rawValue,
                        makeStageRootView: makeStageRootView
                    )
                    .frame(width: viewportSize.width, height: viewportSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 52, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 52, style: .continuous)
                            .strokeBorder(borderColor.opacity(0.6), lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                    .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
                    .scaleEffect(max(0.45, scale))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            hintFooter
        }
        .padding(16)
        .frame(width: 386)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(borderColor.opacity(0.5), lineWidth: 1)
        }
    }

    private var dockHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "film.stack")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "真机外壳 · 衔接演练台")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryColor)
                Text(verbatim: "点画布连线或下方按钮触发真实转场，也可直接在框内手滑")
                    .font(.system(size: 11))
                    .foregroundStyle(secondaryColor)
            }
            Spacer(minLength: 0)
            Button(action: onCloseDock) {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryColor)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "收起演练台"))
        }
    }

    private var presetPicker: some View {
        Menu {
            ForEach(presets) { preset in
                Button {
                    selectedPresetID = preset.id
                    playTriggerID = UUID()
                } label: {
                    HStack {
                        Text(verbatim: preset.title)
                        if preset.id == selectedPresetID {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: currentPresetTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primaryColor)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryColor)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(cardSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(borderColor.opacity(0.45), lineWidth: 1)
            }
        }
    }

    private var speedAndReplayBar: some View {
        HStack(spacing: 6) {
            Picker(selection: $speed) {
                ForEach(AnimationSpeed.allCases) { option in
                    Text(verbatim: option.label).tag(option)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)

            Button {
                playTriggerID = UUID()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.counterclockwise")
                    Text(verbatim: "重播")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(accentColor, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var hintFooter: some View {
        Text(verbatim: speed == .normal
            ? "提示：切到 0.25x / 0.1x 再点「重播」，可逐帧检查导航栏滑入、安全区跳变与弹簧回弹。"
            : "慢动作已开启（仅作用于演练台视口图层，画布缩放不受影响）。")
            .font(.system(size: 11))
            .foregroundStyle(speed == .normal ? secondaryColor : accentColor)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FlowLiveStageViewportRepresentable: UIViewControllerRepresentable {
    let hooks: FlowPhoneViewportHooks
    let viewportSize: CGSize
    let interfaceStyle: UIUserInterfaceStyle
    let presetID: String
    let playTriggerID: UUID
    let layerSpeed: Float
    let makeStageRootView: @MainActor (FlowTransitionStageRequest) -> AnyView

    func makeUIViewController(context: Context) -> FlowPhoneViewportContainer {
        let viewport = FlowPhoneViewportContainer(hooks: hooks)
        viewport.overrideUserInterfaceStyle = interfaceStyle
        viewport.view.frame = CGRect(origin: .zero, size: viewportSize)
        let viewBox = context.coordinator.viewBox
        let request = FlowTransitionStageRequest(
            presetID: presetID,
            playTriggerID: playTriggerID,
            clock: FlowStageClock(layerSpeed: layerSpeed),
            viewportViewBox: viewBox
        )
        let stageHost = UIHostingController(rootView: makeStageRootView(request))
        stageHost.view.frame = viewport.view.bounds
        viewBox.view = stageHost.view
        viewport.embed(stageHost)
        viewport.setVisualsPaused(false)

        let chrome = FlowPhoneChromeOverlay(frame: viewport.view.bounds)
        chrome.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        chrome.isUserInteractionEnabled = false
        chrome.layer.zPosition = 999
        viewport.view.addSubview(chrome)

        context.coordinator.stageHost = stageHost
        context.coordinator.applyLayerSpeed(layerSpeed, to: viewport.view.layer)
        return viewport
    }

    func updateUIViewController(_ viewport: FlowPhoneViewportContainer, context: Context) {
        if viewport.overrideUserInterfaceStyle != interfaceStyle {
            viewport.overrideUserInterfaceStyle = interfaceStyle
        }
        let request = FlowTransitionStageRequest(
            presetID: presetID,
            playTriggerID: playTriggerID,
            clock: FlowStageClock(layerSpeed: layerSpeed),
            viewportViewBox: context.coordinator.viewBox
        )
        context.coordinator.stageHost?.rootView = makeStageRootView(request)
        context.coordinator.applyLayerSpeed(layerSpeed, to: viewport.view.layer)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator {
        weak var stageHost: UIHostingController<AnyView>?
        let viewBox = FlowWeakViewBox()
        private var currentSpeed: Float = 1.0

        func applyLayerSpeed(_ newSpeed: Float, to layer: CALayer) {
            guard abs(currentSpeed - newSpeed) > 0.001 else { return }
            let hostNow = CACurrentMediaTime()
            let parentNow = layer.superlayer?.convertTime(hostNow, from: nil) ?? hostNow
            let localNow = layer.convertTime(parentNow, from: layer.superlayer)
            layer.timeOffset = localNow
            layer.beginTime = parentNow
            layer.speed = newSpeed
            currentSpeed = newSpeed
        }
    }
}
#endif
