import CoreGraphics
import Testing
@testable import FlowCanvasKit

@Suite("FlowCanvasKit Core & AutoLayout Tests")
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

    @Test("AutoLayout places branching DAGs, 4-way directional hubs, and auto-badges without overlap")
    func autoLayoutBranchingAndSpatialHub() {
        let authLane = FlowLaneLayoutInput(
            id: "auth",
            title: "Auth",
            screens: [
                FlowScreenLayoutInput(
                    id: "welcome",
                    title: "Welcome",
                    outgoingEdges: [FlowEdgeDraft(toScreenID: "email", trigger: "Next")]
                ),
                FlowScreenLayoutInput(
                    id: "email",
                    title: "Email",
                    outgoingEdges: [
                        FlowEdgeDraft(toScreenID: "login", trigger: "Existing"),
                        FlowEdgeDraft(toScreenID: "signup", trigger: "New"),
                    ]
                ),
                FlowScreenLayoutInput(id: "login", title: "Login"),
                FlowScreenLayoutInput(id: "signup", title: "Signup"),
            ]
        )

        let spatialLane = FlowLaneLayoutInput(
            id: "main",
            title: "Main Space",
            screens: [
                FlowScreenLayoutInput(id: "upstairs", title: "Upstairs"),
                FlowScreenLayoutInput(id: "history", title: "History"),
                FlowScreenLayoutInput(
                    id: "home",
                    title: "Home",
                    outgoingEdges: [
                        FlowEdgeDraft(toScreenID: "upstairs", fromSide: .top, toSide: .bottom, trigger: "Pull Down"),
                        FlowEdgeDraft(toScreenID: "history", fromSide: .leading, toSide: .trailing, trigger: "Swipe Right"),
                        FlowEdgeDraft(toScreenID: "drawer", fromSide: .trailing, toSide: .leading, trigger: "Swipe Left"),
                    ]
                ),
                FlowScreenLayoutInput(id: "drawer", title: "Drawer"),
            ]
        )

        let graph = FlowAutoLayout.buildGraph(title: "Auto", lanes: [authLane, spatialLane])
        let nodesByID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })

        // Branching badges: 01-1, 01-2, 01-3A, 01-3B
        #expect(nodesByID["welcome"]?.badge == "01-1")
        #expect(nodesByID["email"]?.badge == "01-2")
        #expect(nodesByID["login"]?.badge == "01-3A")
        #expect(nodesByID["signup"]?.badge == "01-3B")
        #expect(nodesByID["login"]!.origin.x == nodesByID["signup"]!.origin.x)
        #expect(nodesByID["signup"]!.origin.y > nodesByID["login"]!.origin.y)

        // 4-way directional hub normalized without negative coordinates or overlaps
        #expect(nodesByID["upstairs"]!.origin.y < nodesByID["home"]!.origin.y)
        #expect(nodesByID["history"]!.origin.x < nodesByID["home"]!.origin.x)
        #expect(nodesByID["drawer"]!.origin.x > nodesByID["home"]!.origin.x)

        // Pairwise non-overlapping across entire canvas
        for i in 0..<graph.nodes.count {
            for j in (i + 1)..<graph.nodes.count {
                #expect(!graph.nodes[i].cardFrame.intersects(graph.nodes[j].cardFrame))
            }
        }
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

    @Test("Property: randomized topologies, mixed viewports, duplicates, cycles, and explicit grids obey non-overlap, finiteness, and determinism")
    func autoLayoutPropertyInvariants() {
        struct SeededRNG {
            var state: UInt64
            mutating func next() -> UInt64 {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                return state
            }
            mutating func int(_ upper: Int) -> Int { Int(next() % UInt64(max(1, upper))) }
            mutating func bool(_ percent: Int = 50) -> Bool { int(100) < percent }
        }

        let sides: [FlowAnchorSide] = [.top, .bottom, .leading, .trailing]
        var rng = SeededRNG(state: 0x5EED_CAFE_1234)

        for trial in 0..<80 {
            let laneCount = rng.int(4)
            var lanes: [FlowLaneLayoutInput] = []
            for l in 0..<laneCount {
                let screenCount = rng.int(18)
                var ids = (0..<screenCount).map { "l\(l)-s\($0)" }
                if screenCount > 2 && rng.bool(25) {
                    // Inject intra-lane duplicate ID
                    ids[screenCount - 1] = ids[0]
                }
                var screens: [FlowScreenLayoutInput] = []
                for (sIdx, id) in ids.enumerated() {
                    let viewport: CGSize = switch rng.int(5) {
                    case 0: CGSize(width: 768, height: 1024)
                    case 1: CGSize(width: 1200, height: 600)
                    case 2: CGSize(width: -100, height: CGFloat.nan)
                    case 3: CGSize(width: CGFloat.infinity, height: 500)
                    default: FlowCanvasNode.defaultViewportSize
                    }
                    let explicitGrid: FlowGridPosition? = rng.bool(15)
                        ? FlowGridPosition(column: rng.int(4), row: rng.int(3))
                        : nil
                    let edgeCount = screenCount == 0 ? 0 : rng.int(4)
                    var edges: [FlowEdgeDraft] = []
                    for _ in 0..<edgeCount {
                        let target = ids[rng.int(ids.count)]
                        edges.append(FlowEdgeDraft(
                            toScreenID: target,
                            fromSide: sides[rng.int(sides.count)],
                            toSide: sides[rng.int(sides.count)],
                            trigger: "t"
                        ))
                    }
                    screens.append(FlowScreenLayoutInput(
                        id: id,
                        title: "Screen \(sIdx)",
                        viewportSize: viewport,
                        explicitGrid: explicitGrid,
                        outgoingEdges: edges
                    ))
                }
                lanes.append(FlowLaneLayoutInput(id: "lane-\(l)", title: "Lane \(l)", screens: screens))
            }

            let metrics = FlowLayoutMetrics(
                horizontalPadding: rng.bool(15) ? -20 : 140,
                topPadding: rng.bool(15) ? .nan : 70,
                laneHeaderHeight: 130,
                columnSpacing: rng.bool(15) ? -50 : 200,
                rowSpacing: rng.bool(15) ? -10 : 110,
                interLaneSpacing: 200,
                maxAutoColumnsPerRow: rng.int(6)
            )

            let g1 = FlowAutoLayout.buildGraph(title: "P\(trial)", lanes: lanes, metrics: metrics)
            let g2 = FlowAutoLayout.buildGraph(title: "P\(trial)", lanes: lanes, metrics: metrics)

            // Determinism
            #expect(g1 == g2)
            // Finite non-negative canvas & nodes
            #expect(g1.canvasSize.width.isFinite && g1.canvasSize.width >= 0)
            #expect(g1.canvasSize.height.isFinite && g1.canvasSize.height >= 0)
            // Unique node IDs & edge IDs & auto badges within each lane
            #expect(Set(g1.nodes.map(\.id)).count == g1.nodes.count)
            #expect(Set(g1.edges.map(\.id)).count == g1.edges.count)
            let laneBadges = Dictionary(grouping: g1.nodes, by: \.laneID)
            for (_, group) in laneBadges {
                #expect(Set(group.map(\.badge)).count == group.count)
            }
            for node in g1.nodes {
                let f = node.cardFrame
                #expect(f.origin.x.isFinite && f.origin.y.isFinite && f.size.width.isFinite && f.size.height.isFinite)
                #expect(f.size.width >= 0 && f.size.height >= 0)
                #expect(f.origin.x >= 0 && f.origin.y >= 0)
            }
            // Pairwise strict interior non-overlap across entire canvas
            for i in 0..<g1.nodes.count {
                for j in (i + 1)..<g1.nodes.count {
                    #expect(!g1.nodes[i].cardFrame.intersects(g1.nodes[j].cardFrame))
                }
            }
        }
    }

    @Test("Counterexample regressions: oversized viewports, duplicate IDs, explicit-grid anchors, empty lanes, and >26 row badges")
    func counterexampleRegressions() {
        // Explicit-grid root places trailing child to its right (not below)
        let anchored = FlowLaneLayoutInput(
            id: "anchor",
            title: "Anchor",
            screens: [
                FlowScreenLayoutInput(
                    id: "root",
                    title: "Root",
                    viewportSize: CGSize(width: 700, height: 1000),
                    explicitGrid: FlowGridPosition(column: 0, row: 0),
                    outgoingEdges: [FlowEdgeDraft(toScreenID: "child", trigger: "Go")]
                ),
                FlowScreenLayoutInput(id: "child", title: "Child"),
                FlowScreenLayoutInput(id: "dup-grid", title: "DupGrid", explicitGrid: FlowGridPosition(column: 0, row: 0)),
                FlowScreenLayoutInput(id: "up-hub", title: "Hub", outgoingEdges: [
                    FlowEdgeDraft(toScreenID: "above", fromSide: .top, toSide: .bottom, trigger: "Up"),
                    FlowEdgeDraft(toScreenID: "left", fromSide: .leading, toSide: .trailing, trigger: "Left"),
                ]),
                FlowScreenLayoutInput(id: "above", title: "Above"),
                FlowScreenLayoutInput(id: "left", title: "Left"),
            ]
        )
        let empty = FlowLaneLayoutInput(id: "empty", title: "Empty", screens: [])
        let starEdges = (0..<30).map { FlowEdgeDraft(toScreenID: "c\($0)", trigger: "go") }
        let tallCol = FlowLaneLayoutInput(
            id: "tall",
            title: "Tall",
            screens: [FlowScreenLayoutInput(id: "r", title: "R", outgoingEdges: starEdges)]
                + (0..<30).map { FlowScreenLayoutInput(id: "c\($0)", title: "C\($0)") }
        )

        let g = FlowAutoLayout.buildGraph(title: "Reg", lanes: [anchored, empty, tallCol])
        let byID = Dictionary(uniqueKeysWithValues: g.nodes.map { ($0.id, $0) })

        #expect(byID["child"]!.origin.x > byID["root"]!.cardFrame.maxX)
        #expect(byID["child"]!.origin.y == byID["root"]!.origin.y)
        #expect(!byID["dup-grid"]!.cardFrame.intersects(byID["root"]!.cardFrame))
        #expect(byID["c26"]!.badge == "03-2AA")
        #expect(byID["c27"]!.badge == "03-2AB")
        // Empty lane should not reserve a phantom 938pt card height
        let emptyLane = g.lane(for: "empty")!
        let tallLane = g.lane(for: "tall")!
        #expect(tallLane.headerOrigin.y - emptyLane.headerOrigin.y == FlowLayoutMetrics.standard.laneHeaderHeight + FlowLayoutMetrics.standard.interLaneSpacing)
    }
}
