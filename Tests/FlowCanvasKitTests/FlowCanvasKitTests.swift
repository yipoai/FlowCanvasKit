import CoreGraphics
import Testing
@testable import FlowCanvasKit

@Suite("FlowCanvasKit Core Tests")
struct FlowCanvasKitTests {
    @Test("Node frames and graph bounding rect calculate expected geometry")
    func graphGeometry() {
        let lane = FlowCanvasLane(
            id: "auth",
            indexNumber: 1,
            shortTitle: "01 Auth",
            title: "Authentication",
            subtitle: "Login & Signup",
            headerOrigin: CGPoint(x: 100, y: 80)
        )
        let nodeA = FlowCanvasNode(
            id: "welcome",
            laneID: "auth",
            badge: "01-1",
            title: "Welcome",
            subtitle: "Entry screen",
            origin: CGPoint(x: 100, y: 200)
        )
        let nodeB = FlowCanvasNode(
            id: "email",
            laneID: "auth",
            badge: "01-2",
            title: "Email",
            subtitle: "Email step",
            origin: CGPoint(x: 720, y: 200)
        )
        let graph = FlowCanvasGraph(
            title: "Sample",
            canvasSize: CGSize(width: 2400, height: 1800),
            lanes: [lane],
            nodes: [nodeA, nodeB],
            defaultInitialLaneID: "auth"
        )

        #expect(nodeA.cardSize == CGSize(width: 421, height: 938))
        #expect(nodeA.viewportFrameInCanvas == CGRect(x: 114, y: 272, width: 393, height: 852))

        let laneBounds = graph.boundingRect(forLaneID: "auth")
        #expect(laneBounds.contains(nodeA.cardFrame))
        #expect(laneBounds.contains(nodeB.cardFrame))
    }

    @Test("Launch options parse custom flags, lane filters, and dump requests")
    func launchOptionsParsing() {
        let options = FlowCanvasLaunchOptions(
            launchFlags: ["--flow-canvas", "--wx-debug-flow-canvas"],
            laneFlags: ["--flow-lane", "--wx-debug-flow-lane"],
            dumpNodeFlags: ["--flow-dump-node", "--wx-debug-flow-dump-node"]
        )

        let args = ["App", "--wx-debug-flow-canvas", "--wx-debug-flow-lane", "onboarding", "--wx-debug-flow-dump-node", "2-paywall", "out.png"]
        #expect(options.isRequested(in: args))
        #expect(options.requestedInitialLaneID(defaultLaneID: "main", in: args) == "onboarding")

        let allArgs = ["App", "--flow-canvas", "--flow-lane", "all"]
        #expect(options.requestedInitialLaneID(defaultLaneID: "main", in: allArgs) == nil)

        let dump = options.dumpNodeRequest(in: args)
        #expect(dump?.nodeID == "2-paywall")
        #expect(dump?.outputPath == "out.png")
    }

    @Test("Stage clock scales choreography delays inversely with layer speed")
    func stageClockScaling() {
        let normal = FlowStageClock(layerSpeed: 1.0)
        let quarter = FlowStageClock(layerSpeed: 0.25)
        let tenth = FlowStageClock(layerSpeed: 0.1)

        #expect(normal.scaledMilliseconds(800) == 800)
        #expect(quarter.scaledMilliseconds(800) == 3200)
        #expect(tenth.scaledMilliseconds(800) == 8000)
    }
}
