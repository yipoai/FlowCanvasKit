# FlowCanvasKit

零第三方依赖的 Swift 6 UIKit + SwiftUI 全量界面画布工作台：**任何 iOS 项目只需 3 步（声明页面、挂一行修饰符、无参跑脚本），即可把 App 内所有真实原生屏幕按业务流铺上 2D 无限缩放画布**，自带单机交互解锁、贝塞尔连线、**`1x / 0.25x / 0.1x` CoreAnimation 慢动作演练台**与**零模拟器 macOS 原生桌面窗口秒开**。

## 为什么任何 iOS 项目都能几分钟接好？

1. **零坐标自动排版（`FlowAutoLayout`）**：不需要算 `(x, y)` 像素坐标和画布宽高——按 `FlowLane / FlowScreen` 列出页面与 `.connects(to:)` 连线，自动完成顺向横排、多分支上下分叉（自动编为 `01-3A / 01-3B`）、上下左右四向抽屉方位排布与车道堆叠。
2. **SwiftUI 与 UIKit 通吃 + 内置导航栏包装**：SwiftUI 视图直接尾随闭包，二级推入页加一个 `navigation: .pushed(title: "...")` 自动包进带安全返回箭头的 `UINavigationController`；UIKit 控制器走 `makeController:` 直接塞入。
3. **根视图一行接入（`.flowCanvasLaunchRoot`）**：正常启动 App 时 `@autoclosure` 不求值、零内存零耗时；带 `--flow-canvas` 启动时自动接管窗口并在 `prepare / cleanup` 内跑隔离沙盒。
4. **零参数桌面启动脚本（`scripts/run-macos-canvas.sh`）**：在任意 iOS 仓库根目录直接执行，自动探测 `.xcworkspace / .xcodeproj` 与主 Scheme，强制注入 `Designed for iPad` 构建并包成原生 macOS 可缩放窗口启动；若工程未配证书或含仅支持模拟器的二进制库，自动回退到 iPad 模拟器。
5. **自带 AI Agent 适配技能（`.agents/skills/ios-flow-canvas/SKILL.md`）**：把该技能软链到工作区后，对任意新 iOS 项目直接让 Agent 按技能扫描路由即可自动生成完整画布。

---

## 3 步快速接入（任何 iOS 项目）

### 第 1 步：添加 Swift Package

```swift
dependencies: [
    .package(url: "https://github.com/yipoai/FlowCanvasKit.git", from: "0.2.0"),
]
```

### 第 2 步：声明业务流与页面（无需写任何坐标）

新建一个 `#if DEBUG` 文件（例如 `Debug/AppFlowCanvas.swift`）：

```swift
#if DEBUG
import FlowCanvasKit
import SwiftUI

@MainActor
enum AppFlowCanvas {
    static func makeDefinition() -> FlowCanvasDefinition {
        FlowCanvasDefinition(
            title: "全量 UIUX",
            defaultInitialLaneID: "main",
            decorateView: { view, _ in
                // 统一给所有单屏注入 Mock Store / 临时 UserDefaults，不必每屏重复写
                AnyView(view)
            }
        ) {
            FlowLane("auth", title: "01 · 登录与注册分支", subtitle: "欢迎页 → 邮箱判别 → 老号登录 / 新号注册") {
                FlowScreen("welcome", title: "欢迎页") {
                    WelcomeView()
                }
                .connects(to: "email", trigger: "继续")

                FlowScreen("email", title: "输入邮箱", navigation: .pushed(title: "邮箱")) {
                    EmailView()
                }
                .connects(to: "login", trigger: "已注册老号")
                .connects(to: "signup", trigger: "未注册新号")

                // 自动分叉为上下两行，并自动编号 01-3A / 01-3B
                FlowScreen("login", title: "密码登录", navigation: .pushed(title: "登录")) {
                    LoginView()
                }
                FlowScreen("signup", title: "设置密码", navigation: .pushed(title: "注册")) {
                    SignUpView()
                }
            }

            FlowLane("main", title: "02 · 主界面与设置") {
                FlowScreen("home", title: "首页") { HomeView() }
                    .connects(to: "settings", trigger: "右上角设置")
                FlowScreen("settings", title: "设置", navigation: .pushed(title: "设置")) {
                    SettingsView()
                }
            }
        }
    }
}
#endif
```

### 第 3 步：根入口加 1 行修饰符 + 一键拉起桌面窗口

SwiftUI `App` 入口：

```swift
@main
struct MyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                #if DEBUG
                .flowCanvasLaunchRoot(AppFlowCanvas.makeDefinition())
                #endif
        }
    }
}
```

> 纯 UIKit（`SceneDelegate`）项目可调一行 `FlowCanvasWindowInstaller.installIfRequested(in: window, fallbackRootViewController: makeMainRoot(), definition: AppFlowCanvas.makeDefinition())`。

在你的 iOS 项目根目录直接运行（零参数自动识别工程与 Scheme）：

```bash
/path/to/FlowCanvasKit/scripts/run-macos-canvas.sh
```

### 快捷键与命令行参数

- **画布快捷键**：`⌘0` 全景总览 · `⌘1 ~ ⌘9` 切对应业务泳道 · `⌘+ / ⌘-` 缩放 · 点单机右上 **`👆 试交互`** 解锁真机点击滑动。
- **启动参数**：
  - `--flow-lane <laneID|all>`：指定启动默认聚焦的泳道或全景。
  - `--flow-dump-node <screenID> <out.png>`：离屏渲染指定单机高清 PNG 到容器临时目录（方便自动化回归核验）。

## License

MIT © Yipo AI
