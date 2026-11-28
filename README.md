# FlowCanvasKit

A zero-dependency Swift 6 UIKit + SwiftUI workbench for mounting **every real production screen of an iOS app side-by-side on an infinite 2D canvas**, complete with interactive single-device unlocking, Bezier flow wires, a **`1x / 0.25x / 0.1x` CoreAnimation slow-motion transition stage**, and a zero-simulator **native macOS desktop window launcher** (`My Mac · Designed for iPad`).

## Highlights

- **100% Real Native Screens (Not Static Snapshots or HTML)**: Every phone card on the canvas embeds your real SwiftUI `View` or UIKit `UIViewController` inside a `393×852` virtual iPhone 17 Pro viewport (`compact × regular` size classes, Dynamic Island & Home Indicator `59pt / 34pt` safe area stage, and local Light/Dark trait override).
- **Infinite 2D Pan/Zoom + Progressive Mount**: Powered by `UIScrollView` + `CAShapeLayer` flow curves, keyboard shortcuts (`⌘0` Fit All, `⌘1…⌘9` Fit Lane, `⌘+ / ⌘-` Zoom), eager background prewarming on macOS/Simulator, and viewport-only lazy mounting on physical iOS devices to prevent Jetsam OOM.
- **Shielded Pan vs. Live Single-Device Interaction**: Cards start shielded (and notify hooks to pause offscreen shaders/loops); click **`👆 试交互`** on any phone to unlock live taps, scrolling, sheets, and navigation inside that screen.
- **Hardware Slow-Motion Transition Stage (`1x / 0.25x / 0.1x`)**: Collapsible right-side stage dock runs your app's real root container or transition choreography with `CALayer.speed` + `FlowStageClock` slow-motion synchronization so you can inspect navigation bars, safe-area handoffs, and spring curves frame-by-frame.
- **Native macOS Window Runner (`scripts/run-macos-canvas.sh`)**: Compiles any Apple Silicon iOS project for `platform=macOS,variant=Designed for iPad`, wraps it in a `WrappedBundle`, and opens a resizable macOS desktop window in seconds without booting an iPad Simulator.

## Installation (Swift Package Manager)

```swift
dependencies: [
    .package(url: "https://github.com/yipoai/FlowCanvasKit.git", from: "0.1.0"),
]
```

Gate your host integration behind `#if DEBUG` so production App Store builds strip the workbench completely.

## Quick Start

```swift
#if DEBUG
import FlowCanvasKit
import SwiftUI
import UIKit

struct AppDebugFlowCanvas: View {
    private let graph = FlowCanvasGraph(
        title: "App Flows",
        canvasSize: CGSize(width: 2400, height: 1800),
        lanes: [
            FlowCanvasLane(
                id: "auth",
                indexNumber: 1,
                shortTitle: "01 Auth",
                title: "01 · Sign In & Onboarding",
                subtitle: "Welcome → Email → Verification",
                headerOrigin: CGPoint(x: 140, y: 70)
            ),
        ],
        nodes: [
            FlowCanvasNode(
                id: "welcome",
                laneID: "auth",
                badge: "01-1",
                title: "Welcome",
                subtitle: "Entry screen",
                origin: CGPoint(x: 140, y: 200)
            ),
            FlowCanvasNode(
                id: "email",
                laneID: "auth",
                badge: "01-2",
                title: "Email Step",
                subtitle: "Account lookup",
                origin: CGPoint(x: 760, y: 200)
            ),
        ],
        edges: [
            FlowCanvasEdge(
                id: "e-1",
                laneID: "auth",
                fromNodeID: "welcome",
                fromSide: .trailing,
                toNodeID: "email",
                toSide: .leading,
                trigger: "Continue with Email",
                presetID: "auth-push"
            ),
        ],
        presets: [
            FlowTransitionPreset(
                id: "auth-push",
                title: "Welcome → Email Push",
                shortActionLabel: "▶ Preview Push"
            ),
        ],
        defaultInitialLaneID: "auth"
    )

    var body: some View {
        FlowCanvasScreen(
            graph: graph,
            makeScreen: { node, _ in
                switch node.id {
                case "email":
                    UIHostingController(rootView: Text("Email View"))
                default:
                    UIHostingController(rootView: Text("Welcome View"))
                }
            },
            makeStageRootView: { request in
                AnyView(Text("Live Stage: \(request.presetID)"))
            }
        )
    }
}
#endif
```

## Launching as a Native macOS Desktop Window

```bash
chmod +x scripts/run-macos-canvas.sh
./scripts/run-macos-canvas.sh --project YourApp.xcodeproj --scheme YourApp
```

## License

MIT © Yipo AI
