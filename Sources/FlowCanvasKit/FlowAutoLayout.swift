import CoreGraphics
import Foundation

public struct FlowGridPosition: Hashable, Sendable {
    public let column: Int
    public let row: Int

    public init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }
}

public struct FlowLayoutMetrics: Sendable, Equatable {
    public var horizontalPadding: CGFloat
    public var topPadding: CGFloat
    public var laneHeaderHeight: CGFloat
    public var columnSpacing: CGFloat
    public var rowSpacing: CGFloat
    public var interLaneSpacing: CGFloat
    public var maxAutoColumnsPerRow: Int

    public init(
        horizontalPadding: CGFloat = 140,
        topPadding: CGFloat = 70,
        laneHeaderHeight: CGFloat = 130,
        columnSpacing: CGFloat = 200,
        rowSpacing: CGFloat = 110,
        interLaneSpacing: CGFloat = 200,
        maxAutoColumnsPerRow: Int = 8
    ) {
        self.horizontalPadding = horizontalPadding
        self.topPadding = topPadding
        self.laneHeaderHeight = laneHeaderHeight
        self.columnSpacing = columnSpacing
        self.rowSpacing = rowSpacing
        self.interLaneSpacing = interLaneSpacing
        self.maxAutoColumnsPerRow = max(1, maxAutoColumnsPerRow)
    }

    public static let standard = FlowLayoutMetrics()
}

public struct FlowEdgeDraft: Hashable, Sendable {
    public var id: String?
    public let toScreenID: String
    public var fromSide: FlowAnchorSide
    public var toSide: FlowAnchorSide
    public var trigger: String
    public var presetID: String

    public init(
        id: String? = nil,
        toScreenID: String,
        fromSide: FlowAnchorSide = .trailing,
        toSide: FlowAnchorSide = .leading,
        trigger: String,
        presetID: String = ""
    ) {
        self.id = id
        self.toScreenID = toScreenID
        self.fromSide = fromSide
        self.toSide = toSide
        self.trigger = trigger
        self.presetID = presetID
    }
}

public struct FlowScreenLayoutInput: Sendable {
    public let id: String
    public var badge: String?
    public let title: String
    public var subtitle: String
    public var viewportSize: CGSize
    public var explicitOrigin: CGPoint?
    public var explicitGrid: FlowGridPosition?
    public var outgoingEdges: [FlowEdgeDraft]

    public init(
        id: String,
        badge: String? = nil,
        title: String,
        subtitle: String = "",
        viewportSize: CGSize = FlowCanvasNode.defaultViewportSize,
        explicitOrigin: CGPoint? = nil,
        explicitGrid: FlowGridPosition? = nil,
        outgoingEdges: [FlowEdgeDraft] = []
    ) {
        self.id = id
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.viewportSize = viewportSize
        self.explicitOrigin = explicitOrigin
        self.explicitGrid = explicitGrid
        self.outgoingEdges = outgoingEdges
    }
}

public struct FlowLaneLayoutInput: Sendable {
    public let id: String
    public var indexNumber: Int?
    public var shortTitle: String?
    public let title: String
    public var subtitle: String
    public var explicitHeaderOrigin: CGPoint?
    public var screens: [FlowScreenLayoutInput]

    public init(
        id: String,
        indexNumber: Int? = nil,
        shortTitle: String? = nil,
        title: String,
        subtitle: String = "",
        explicitHeaderOrigin: CGPoint? = nil,
        screens: [FlowScreenLayoutInput]
    ) {
        self.id = id
        self.indexNumber = indexNumber
        self.shortTitle = shortTitle
        self.title = title
        self.subtitle = subtitle
        self.explicitHeaderOrigin = explicitHeaderOrigin
        self.screens = screens
    }
}

public enum FlowAutoLayout {
    public static func buildGraph(
        title: String,
        lanes: [FlowLaneLayoutInput],
        presets: [FlowTransitionPreset] = [],
        defaultInitialLaneID: String? = nil,
        metrics: FlowLayoutMetrics = .standard
    ) -> FlowCanvasGraph {
        var resolvedLanes: [FlowCanvasLane] = []
        var resolvedNodes: [FlowCanvasNode] = []
        var resolvedEdges: [FlowCanvasEdge] = []

        let defaultCardWidth = FlowCanvasNode.defaultViewportSize.width + FlowCanvasNode.defaultCardPadding * 2
        let defaultCardHeight = FlowCanvasNode.defaultHeaderHeight + FlowCanvasNode.defaultViewportSize.height + FlowCanvasNode.defaultCardPadding * 2
        let colPitch = defaultCardWidth + metrics.columnSpacing
        let rowPitch = defaultCardHeight + metrics.rowSpacing

        var currentLaneY = metrics.topPadding
        var maxRight: CGFloat = 1600
        var maxBottom: CGFloat = 1200

        for (idx, laneInput) in lanes.enumerated() {
            let number = laneInput.indexNumber ?? (idx + 1)
            let numberPrefix = String(format: "%02d", number)
            let shortTitle = laneInput.shortTitle ?? "\(numberPrefix) \(laneInput.title)"
            let headerOrigin = laneInput.explicitHeaderOrigin ?? CGPoint(x: metrics.horizontalPadding, y: currentLaneY)

            resolvedLanes.append(
                FlowCanvasLane(
                    id: laneInput.id,
                    indexNumber: number,
                    shortTitle: shortTitle,
                    title: laneInput.title,
                    subtitle: laneInput.subtitle,
                    headerOrigin: headerOrigin
                )
            )

            let gridPositions = computeLaneGridPositions(screens: laneInput.screens, maxCols: metrics.maxAutoColumnsPerRow)
            let autoBadges = computeAutoBadges(laneNumberPrefix: numberPrefix, screens: laneInput.screens, gridPositions: gridPositions)

            let nodesStartY = headerOrigin.y + metrics.laneHeaderHeight
            var laneMaxBottom = nodesStartY + defaultCardHeight

            for (screenIdx, screen) in laneInput.screens.enumerated() {
                let grid = gridPositions[screen.id] ?? FlowGridPosition(column: screenIdx, row: 0)
                let origin = screen.explicitOrigin ?? CGPoint(
                    x: headerOrigin.x + CGFloat(grid.column) * colPitch,
                    y: nodesStartY + CGFloat(grid.row) * rowPitch
                )
                let badge = screen.badge ?? autoBadges[screen.id] ?? "\(numberPrefix)-\(screenIdx + 1)"
                let node = FlowCanvasNode(
                    id: screen.id,
                    laneID: laneInput.id,
                    badge: badge,
                    title: screen.title,
                    subtitle: screen.subtitle,
                    origin: origin,
                    viewportSize: screen.viewportSize
                )
                resolvedNodes.append(node)
                maxRight = max(maxRight, node.cardFrame.maxX)
                laneMaxBottom = max(laneMaxBottom, node.cardFrame.maxY)
                maxBottom = max(maxBottom, node.cardFrame.maxY)

                for (edgeIdx, draft) in screen.outgoingEdges.enumerated() {
                    let edgeID = draft.id ?? "e-\(laneInput.id)-\(screen.id)-\(draft.toScreenID)-\(edgeIdx)"
                    resolvedEdges.append(
                        FlowCanvasEdge(
                            id: edgeID,
                            laneID: laneInput.id,
                            fromNodeID: screen.id,
                            fromSide: draft.fromSide,
                            toNodeID: draft.toScreenID,
                            toSide: draft.toSide,
                            trigger: draft.trigger,
                            presetID: draft.presetID
                        )
                    )
                }
            }

            currentLaneY = laneMaxBottom + metrics.interLaneSpacing
        }

        let canvasSize = CGSize(
            width: maxRight + metrics.horizontalPadding * 1.5,
            height: maxBottom + metrics.topPadding * 2.0
        )

        return FlowCanvasGraph(
            title: title,
            canvasSize: canvasSize,
            lanes: resolvedLanes,
            nodes: resolvedNodes,
            edges: resolvedEdges,
            presets: presets,
            defaultInitialLaneID: defaultInitialLaneID
        )
    }

    private static func computeLaneGridPositions(
        screens: [FlowScreenLayoutInput],
        maxCols: Int
    ) -> [String: FlowGridPosition] {
        guard !screens.isEmpty else { return [:] }
        let screenIDSet = Set(screens.map(\.id))
        let screensByID = Dictionary(uniqueKeysWithValues: screens.map { ($0.id, $0) })

        var assigned: [String: FlowGridPosition] = [:]
        var occupied: Set<FlowGridPosition> = []
        var hasExplicitGrid = false

        for screen in screens {
            if let explicit = screen.explicitGrid {
                assigned[screen.id] = explicit
                occupied.insert(explicit)
                hasExplicitGrid = true
            }
        }

        var incomingCount: [String: Int] = Dictionary(uniqueKeysWithValues: screens.map { ($0.id, 0) })
        var outgoingByID: [String: [FlowEdgeDraft]] = [:]
        var undirectedNeighbors: [String: Set<String>] = Dictionary(uniqueKeysWithValues: screens.map { ($0.id, []) })

        for screen in screens {
            let validEdges = screen.outgoingEdges.filter { screenIDSet.contains($0.toScreenID) && $0.toScreenID != screen.id }
            outgoingByID[screen.id] = validEdges
            for edge in validEdges {
                incomingCount[edge.toScreenID, default: 0] += 1
                undirectedNeighbors[screen.id, default: []].insert(edge.toScreenID)
                undirectedNeighbors[edge.toScreenID, default: []].insert(screen.id)
            }
        }

        var nextStandaloneCol = 0
        var nextStandaloneRow = 0

        func reserveFreePosition(preferredCol: Int, preferredRow: Int) -> FlowGridPosition {
            var r = preferredRow
            while occupied.contains(FlowGridPosition(column: preferredCol, row: r)) {
                r += 1
            }
            let pos = FlowGridPosition(column: preferredCol, row: r)
            occupied.insert(pos)
            return pos
        }

        func placeDFS(from id: String) {
            guard let parentPos = assigned[id] else { return }
            let edges = outgoingByID[id] ?? []
            for edge in edges {
                let childID = edge.toScreenID
                guard assigned[childID] == nil else { continue }
                let delta = directionalGridDelta(from: edge.fromSide, to: edge.toSide)
                let pos = reserveFreePosition(
                    preferredCol: parentPos.column + delta.dc,
                    preferredRow: parentPos.row + delta.dr
                )
                assigned[childID] = pos
                placeDFS(from: childID)
            }
        }

        // 1. 先排有连线关系的连通分量（从入度为 0 的根出发）
        let orderedRoots = screens
            .filter { (incomingCount[$0.id] ?? 0) == 0 && !(undirectedNeighbors[$0.id]?.isEmpty ?? true) }
            .map(\.id)

        for rootID in orderedRoots where assigned[rootID] == nil {
            let startPos = reserveFreePosition(preferredCol: nextStandaloneCol, preferredRow: nextStandaloneRow)
            assigned[rootID] = startPos
            placeDFS(from: rootID)
            let maxColUsed = assigned.values.map(\.column).max() ?? nextStandaloneCol
            nextStandaloneCol = maxColUsed + 1
        }

        // 2. 处理可能带环或反向边未触达的连通节点
        for screen in screens where assigned[screen.id] == nil && !(undirectedNeighbors[screen.id]?.isEmpty ?? true) {
            let startPos = reserveFreePosition(preferredCol: nextStandaloneCol, preferredRow: nextStandaloneRow)
            assigned[screen.id] = startPos
            placeDFS(from: screen.id)
            let maxColUsed = assigned.values.map(\.column).max() ?? nextStandaloneCol
            nextStandaloneCol = maxColUsed + 1
        }

        // 3. 处理完全无连线的独立屏幕（按声明顺序从左往右平铺，超宽自动折行）
        for screen in screens where assigned[screen.id] == nil {
            if nextStandaloneCol >= maxCols {
                nextStandaloneCol = 0
                nextStandaloneRow += 1
            }
            let pos = reserveFreePosition(preferredCol: nextStandaloneCol, preferredRow: nextStandaloneRow)
            assigned[screen.id] = pos
            nextStandaloneCol = pos.column + 1
        }

        // 4. 若没有显式网格锁死，且因 `.top` / `.leading` 方向边出现负行列，整体平移归一化到 (0, 0)
        if !hasExplicitGrid, !assigned.isEmpty {
            let minCol = assigned.values.map(\.column).min() ?? 0
            let minRow = assigned.values.map(\.row).min() ?? 0
            if minCol < 0 || minRow < 0 {
                let shiftCol = minCol < 0 ? -minCol : 0
                let shiftRow = minRow < 0 ? -minRow : 0
                for (id, pos) in assigned where screensByID[id]?.explicitGrid == nil {
                    assigned[id] = FlowGridPosition(column: pos.column + shiftCol, row: pos.row + shiftRow)
                }
            }
        }

        return assigned
    }

    private static func directionalGridDelta(from: FlowAnchorSide, to: FlowAnchorSide) -> (dc: Int, dr: Int) {
        switch (from, to) {
        case (.top, _): return (0, -1)
        case (.bottom, _): return (0, 1)
        case (.leading, _): return (-1, 0)
        case (.trailing, _): return (1, 0)
        }
    }

    private static func computeAutoBadges(
        laneNumberPrefix: String,
        screens: [FlowScreenLayoutInput],
        gridPositions: [String: FlowGridPosition]
    ) -> [String: String] {
        let groupedByCol = Dictionary(grouping: screens) { screen in
            gridPositions[screen.id]?.column ?? 0
        }
        var badges: [String: String] = [:]
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

        for (col, group) in groupedByCol {
            if group.count == 1, let only = group.first {
                badges[only.id] = "\(laneNumberPrefix)-\(col + 1)"
            } else {
                let sorted = group.sorted {
                    (gridPositions[$0.id]?.row ?? 0) < (gridPositions[$1.id]?.row ?? 0)
                }
                for (idx, item) in sorted.enumerated() {
                    let suffix = idx < letters.count ? String(letters[idx]) : "\(idx + 1)"
                    badges[item.id] = "\(laneNumberPrefix)-\(col + 1)\(suffix)"
                }
            }
        }
        return badges
    }
}
