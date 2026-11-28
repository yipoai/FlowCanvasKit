---
name: ios-flow-canvas
description: Adapt ANY iOS (SwiftUI or UIKit) project to FlowCanvasKit so all real production screens render side-by-side on an interactive 2D infinite canvas with a 0.25x/0.1x slow-motion transition stage and open directly as a native macOS window. Activate when the user asks to draw/mount/adapt an iOS project's UI/UX screens onto a Flow Canvas ("画布", "流程画布", "全量界面画布", "FlowCanvas", "FlowCanvasKit").
---

# iOS Flow Canvas Adaptation Guide (`FlowCanvasKit`)

Use this skill to mount every real screen of **any iOS project** onto `FlowCanvasKit` in minutes—with **zero manual pixel math**, **100% real native views**, **strict sandbox data isolation**, and **one-command macOS desktop window launch**.

## 1. Add `FlowCanvasKit` Dependency

Add `https://github.com/yipoai/FlowCanvasKit.git` (`from: "0.2.0"`) via Swift Package Manager:
- If the app has a local Swift package (e.g. `Packages/Core` or `Packages/Env`), add `.package(url: "https://github.com/yipoai/FlowCanvasKit.git", from: "0.2.0")` there (with `#if DEBUG @_exported import FlowCanvasKit #endif`) to avoid hand-editing `.xcodeproj/project.pbxproj`.
- Otherwise, add the package dependency to the app target in Xcode / `Package.swift` / `Project.swift` (Tuist).

## 2. Survey the App's Routes & Screens First

Before writing code, scan the codebase in parallel for:
1. Root router / `App` struct / `SceneDelegate` (auth gate, onboarding gate, main tab/shell).
2. `NavigationStack` / `navigationDestination(for:)` enums, `TabView` tabs, sidebars/drawers, and key sheets/paywalls.
3. Environment dependencies (`@Environment`, `@EnvironmentObject`, stores, repositories) needed to preview screens offline without touching real user state.

Group screens into logical user-journey lanes (typically 3–8 lanes: Auth, Onboarding, Main Tabs/Space, Core Feature Flows, Profile/Settings, Paywall/Billing).

## 3. Sandbox Isolation Rules (Mandatory)

Never mutate real user state when opening the canvas:
- Use an ephemeral `UserDefaults(suiteName: "debug.flow-canvas.\(UUID().uuidString)")` + `.defaultAppStorage(sandboxDefaults)`.
- Use temporary files in `FileManager.default.temporaryDirectory` (deleted in `cleanup`) or in-memory mock repositories—never write to `UserDefaults.standard`, Keychain, or production SQLite/SwiftData stores.
- Gate ALL canvas adapter code inside `#if DEBUG` so `Release` builds contain zero canvas code.

## 4. Declare Lanes & Screens with Zero Coordinates (`FlowCanvasDefinition`)

Create a single `#if DEBUG` file (e.g. `Debug/AppFlowCanvas.swift`). Do **not** calculate `(x, y)` coordinates—`FlowAutoLayout` automatically computes horizontal chains, branch forks (`01-4A` / `01-4B`), directional drawers (`.top` / `.bottom` / `.leading` / `.trailing`), badges, and total canvas bounds:

```swift
#if DEBUG
import FlowCanvasKit
import SwiftUI

@MainActor
enum AppFlowCanvas {
    static func makeDefinition() -> FlowCanvasDefinition {
        let sandbox = AppCanvasSandbox()
        return FlowCanvasDefinition(
            title: "All Screens",
            defaultInitialLaneID: "main",
            presets: [
                FlowTransitionPreset(id: "push-detail", title: "Home → Detail Push", shortActionLabel: "▶ Push"),
            ],
            prepare: { await sandbox.prepare() },
            cleanup: { sandbox.cleanup() },
            decorateView: { view, _ in
                AnyView(
                    view
                        .defaultAppStorage(sandbox.defaults)
                        .environment(sandbox.appStore)
                )
            },
            makeStageRootView: { request in
                AnyView(AppLiveTransitionStage(sandbox: sandbox, request: request))
            }
        ) {
            FlowLane("auth", title: "01 · Sign In & Sign Up", subtitle: "Entry → Email → Login / Register") {
                FlowScreen("welcome", title: "Welcome") {
                    WelcomeView()
                }
                .connects(to: "email", trigger: "Continue")

                FlowScreen("email", title: "Email Lookup", navigation: .pushed(title: "Email")) {
                    EmailView()
                }
                .connects(to: "login", trigger: "Existing User")
                .connects(to: "register", trigger: "New User")

                FlowScreen("login", title: "Password Login", navigation: .pushed(title: "Sign In")) {
                    PasswordView()
                }
                FlowScreen("register", title: "Create Account", navigation: .pushed(title: "Register")) {
                    RegisterView()
                }
            }

            FlowLane("main", title: "02 · Main Experience") {
                FlowScreen("home", title: "Home") { HomeView() }
                    .connects(to: "detail", trigger: "Tap Card", preset: "push-detail")
                FlowScreen("detail", title: "Detail", navigation: .pushed(title: "Detail")) {
                    DetailView()
                }
            }
        }
    }
}
#endif
```

### Key Adapter Tips
- **Pushed Screens**: Pass `navigation: .pushed(title: "...")` so `FlowCanvasKit` wraps the view in a `UINavigationController` with a safe `<` chevron that won't pop to a blank screen.
- **UIKit Screens**: Use `FlowScreen("chat", title: "Chat", makeController: { ctx in MyChatViewController() })`.
- **In-Viewport Modals**: Avoid triggering system `.fullScreenCover` during passive canvas browsing; render full-screen overlays inside the `393×852` card `ZStack` when inside the canvas.
- **Paywall `.presentationBackground`**: SwiftUI ignores `.presentationBackground` outside sheets—attach custom paywall backgrounds via `.background` when hosted inline on the canvas.

## 5. One-Line App Root Hook

In the app's `@main` SwiftUI root view:

```swift
RootView()
    #if DEBUG
    .flowCanvasLaunchRoot(AppFlowCanvas.makeDefinition())
    #endif
```

*(For UIKit `SceneDelegate` apps, call `FlowCanvasWindowInstaller.installIfRequested(in: window, fallbackRootViewController: ..., definition: AppFlowCanvas.makeDefinition())`.)*

## 6. Launch & Visually Verify

Run the zero-config launcher from the iOS project directory:

```bash
/path/to/FlowCanvasKit/scripts/run-macos-canvas.sh
```

- To dump any rendered phone card to `URL.temporaryDirectory` for visual inspection:
  ```bash
  /path/to/FlowCanvasKit/scripts/run-macos-canvas.sh -- --flow-dump-node <screen-id> verify.png
  ```
- Also verify `xcodebuild -configuration Release -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build` succeeds with zero warnings/regressions.
