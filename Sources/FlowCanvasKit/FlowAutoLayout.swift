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
        self.horizontalPadding = flowSanitizeNonNegative(horizontalPadding, fallback: 140)
        self.topPadding = flowSanitizeNonNegative(topPadding, fallback: 70)
        self.laneHeaderHeight = flowSanitizeNonNegative(laneHeaderHeight, fallback: 130)
        self.columnSpacing = flowSanitizeNonNegative(columnSpacing, fallback: 200)
        self.rowSpacing = flowSanitizeNonNegative(rowSpacing, fallback: 110)
        self.interLaneSpacing = flowSanitizeNonNegative(interLaneSpacing, fallback: 200)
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
        self.viewportSize = flowSanitizeSize(viewportSize, fallback: FlowCanvasNode.defaultViewportSize)
        self.explicitOrigin = explicitOrigin.map { flowSanitizePoint($0) }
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
        var usedEdgeIDs: Set<String> = []
        var seenScreenIDs: Set<String> = []

        for (idx, laneInput) in lanes.enumerated() {
            let number = laneInput.indexNumber ?? (idx + 1)
            let numberPrefix = String(format: "%02d", number)
            let shortTitle = laneInput.shortTitle ?? "\(numberPrefix) \(laneInput.title)"
            let headerOrigin = laneInput.explicitHeaderOrigin.map { flowSanitizePoint($0) }
                ?? CGPoint(x: metrics.horizontalPadding, y: currentLaneY)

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

            // Deduplicate screen IDs deterministically (first declaration wins) so dictionary indexing never traps.
            var uniqueScreens: [FlowScreenLayoutInput] = []
            uniqueScreens.reserveCapacity(laneInput.screens.count)
            for screen in laneInput.screens where seenScreenIDs.insert(screen.id).inserted {
                uniqueScreens.append(screen)
            }

            let gridPositions = computeLaneGridPositions(screens: uniqueScreens, maxCols: metrics.maxAutoColumnsPerRow)
            let autoBadges = computeAutoBadges(laneNumberPrefix: numberPrefix, screens: uniqueScreens, gridPositions: gridPositions)

            // Expand columns/rows that hold oversized viewports while staying bit-identical for default viewports.
            var extraColWidth: [Int: CGFloat] = [:]
            var extraRowHeight: [Int: CGFloat] = [:]
            for (screenIdx, screen) in uniqueScreens.enumerated() where screen.explicitOrigin == nil {
                let grid = gridPositions[screen.id] ?? FlowGridPosition(column: screenIdx, row: 0)
                let cardWidth = screen.viewportSize.width + FlowCanvasNode.defaultCardPadding * 2
                let cardHeight = FlowCanvasNode.defaultHeaderHeight + screen.viewportSize.height + FlowCanvasNode.defaultCardPadding * 2
                if cardWidth > defaultCardWidth {
                    extraColWidth[grid.column] = max(extraColWidth[grid.column] ?? 0, cardWidth - defaultCardWidth)
                }
                if cardHeight > defaultCardHeight {
                    extraRowHeight[grid.row] = max(extraRowHeight[grid.row] ?? 0, cardHeight - defaultCardHeight)
                }
            }
            let axisX = SparseAxisOffsets(basePitch: colPitch, extras: extraColWidth)
            let axisY = SparseAxisOffsets(basePitch: rowPitch, extras: extraRowHeight)

            let nodesStartY = headerOrigin.y + metrics.laneHeaderHeight
            var laneMaxBottom = nodesStartY

            for (screenIdx, screen) in uniqueScreens.enumerated() {
                let grid = gridPositions[screen.id] ?? FlowGridPosition(column: screenIdx, row: 0)
                let origin = screen.explicitOrigin ?? CGPoint(
                    x: headerOrigin.x + axisX.offset(for: grid.column),
                    y: nodesStartY + axisY.offset(for: grid.row)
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
                    let baseEdgeID = draft.id ?? "e-\(laneInput.id)-\(screen.id)-\(draft.toScreenID)-\(edgeIdx)"
                    var edgeID = baseEdgeID
                    if !usedEdgeIDs.insert(edgeID).inserted {
                        var disambiguator = 1
                        repeat {
                            edgeID = "\(baseEdgeID)#\(disambiguator)"
                            disambiguator += 1
                        } while !usedEdgeIDs.insert(edgeID).inserted
                    }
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

            currentLaneY = max(currentLaneY, laneMaxBottom + metrics.interLaneSpacing)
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

    private struct SparseAxisOffsets {
        let basePitch: CGFloat
        let posIndices: [Int]
        let posPrefix: [CGFloat]
        let negIndices: [Int]
        let negPrefix: [CGFloat]

        init(basePitch: CGFloat, extras: [Int: CGFloat]) {
            self.basePitch = basePitch
            if extras.isEmpty {
                self.posIndices = []
                self.posPrefix = []
                self.negIndices = []
                self.negPrefix = []
                return
            }
            var pos: [(Int, CGFloat)] = []
            var neg: [(Int, CGFloat)] = []
            for (index, extra) in extras where extra > 0 {
                if index >= 0 {
                    pos.append((index, extra))
                } else {
                    neg.append((index, extra))
                }
            }
            pos.sort { $0.0 < $1.0 }
            neg.sort { $0.0 > $1.0 }
            var pIdx: [Int] = []
            var pSum: [CGFloat] = []
            var running: CGFloat = 0
            for (i, e) in pos {
                running += e
                pIdx.append(i)
                pSum.append(running)
            }
            self.posIndices = pIdx
            self.posPrefix = pSum

            var nIdx: [Int] = []
            var nSum: [CGFloat] = []
            running = 0
            for (i, e) in neg {
                running += e
                nIdx.append(i)
                nSum.append(running)
            }
            self.negIndices = nIdx
            self.negPrefix = nSum
        }

        func offset(for index: Int) -> CGFloat {
            let base = CGFloat(index) * basePitch
            if index > 0, !posIndices.isEmpty {
                // Sum extras strictly below index (0 <= k < index) via binary search.
                var lo = 0
                var hi = posIndices.count
                while lo < hi {
                    let mid = (lo + hi) >> 1
                    if posIndices[mid] < index { lo = mid + 1 } else { hi = mid }
                }
                return lo > 0 ? base + posPrefix[lo - 1] : base
            }
            if index < 0, !negIndices.isEmpty {
                // Sum extras in [index, -1] (negIndices sorted descending).
                var lo = 0
                var hi = negIndices.count
                while lo < hi {
                    let mid = (lo + hi) >> 1
                    if negIndices[mid] >= index { lo = mid + 1 } else { hi = mid }
                }
                return lo > 0 ? base - negPrefix[lo - 1] : base
            }
            return base
        }
    }

    private static func computeLaneGridPositions(
        screens: [FlowScreenLayoutInput],
        maxCols: Int
    ) -> [String: FlowGridPosition] {
        guard !screens.isEmpty else { return [:] }
        var screenIDSet: Set<String> = []
        screenIDSet.reserveCapacity(screens.count)
        for screen in screens { screenIDSet.insert(screen.id) }

        var assigned: [String: FlowGridPosition] = [:]
        assigned.reserveCapacity(screens.count)
        var occupied: Set<FlowGridPosition> = []
        occupied.reserveCapacity(screens.count)
        // Path-compressed DSU over occupied rows per column (amortized O(alpha(N)) per probe).
        var nextFreeAfter: [FlowGridPosition: Int] = [:]
        nextFreeAfter.reserveCapacity(screens.count)
        var explicitIDs: Set<String> = []
        var maxColUsed = Int.min

        func recordAssigned(_ id: String, at pos: FlowGridPosition) {
            assigned[id] = pos
            if pos.column > maxColUsed { maxColUsed = pos.column }
        }

        func reserveFreePosition(preferredCol: Int, preferredRow: Int) -> FlowGridPosition {
            var r = preferredRow
            var visited: [Int] = []
            while occupied.contains(FlowGridPosition(column: preferredCol, row: r)) {
                visited.append(r)
                r = nextFreeAfter[FlowGridPosition(column: preferredCol, row: r)] ?? (r + 1)
            }
            let pos = FlowGridPosition(column: preferredCol, row: r)
            occupied.insert(pos)
            let nextRow = r + 1
            for v in visited {
                nextFreeAfter[FlowGridPosition(column: preferredCol, row: v)] = nextRow
            }
            nextFreeAfter[pos] = nextRow
            return pos
        }

        for screen in screens {
            if let explicit = screen.explicitGrid {
                let pos = reserveFreePosition(preferredCol: explicit.column, preferredRow: explicit.row)
                recordAssigned(screen.id, at: pos)
                explicitIDs.insert(screen.id)
            }
        }

        var incomingCount: [String: Int] = [:]
        incomingCount.reserveCapacity(screens.count)
        var outgoingByID: [String: [FlowEdgeDraft]] = [:]
        outgoingByID.reserveCapacity(screens.count)
        var connectedIDs: Set<String> = []
        connectedIDs.reserveCapacity(screens.count)

        for screen in screens {
            var validEdges: [FlowEdgeDraft] = []
            for edge in screen.outgoingEdges where screenIDSet.contains(edge.toScreenID) && edge.toScreenID != screen.id {
                validEdges.append(edge)
                incomingCount[edge.toScreenID, default: 0] += 1
                connectedIDs.insert(screen.id)
                connectedIDs.insert(edge.toScreenID)
            }
            if !validEdges.isEmpty {
                outgoingByID[screen.id] = validEdges
            }
        }

        var nextStandaloneCol = 0
        var nextStandaloneRow = 0

        // Iterative preorder DFS avoids stack overflow on deep chains while keeping exact edge order.
        func placeDFS(from startID: String) {
            var stack: [(id: String, edgeIndex: Int)] = [(startID, 0)]
            while !stack.isEmpty {
                let topIdx = stack.count - 1
                let currentID = stack[topIdx].id
                let edgeIndex = stack[topIdx].edgeIndex
                guard let edges = outgoingByID[currentID], edgeIndex < edges.count else {
                    stack.removeLast()
                    continue
                }
                stack[topIdx].edgeIndex = edgeIndex + 1
                let edge = edges[edgeIndex]
                let childID = edge.toScreenID
                guard assigned[childID] == nil, let parentPos = assigned[currentID] else { continue }
                let delta = directionalGridDelta(from: edge.fromSide, to: edge.toSide)
                let pos = reserveFreePosition(
                    preferredCol: parentPos.column + delta.dc,
                    preferredRow: parentPos.row + delta.dr
                )
                recordAssigned(childID, at: pos)
                stack.append((childID, 0))
            }
        }

        // 0. Expand unplaced descendants attached to explicit-grid anchors first.
        if !explicitIDs.isEmpty {
            for screen in screens where explicitIDs.contains(screen.id) && outgoingByID[screen.id] != nil {
                placeDFS(from: screen.id)
            }
            if maxColUsed != Int.min {
                nextStandaloneCol = max(0, maxColUsed + 1)
            }
        }

        // 1. 先排有连线关系的连通分量（从入度为 0 的根出发）
        for screen in screens where assigned[screen.id] == nil && (incomingCount[screen.id] ?? 0) == 0 && connectedIDs.contains(screen.id) {
            let startPos = reserveFreePosition(preferredCol: nextStandaloneCol, preferredRow: nextStandaloneRow)
            recordAssigned(screen.id, at: startPos)
            placeDFS(from: screen.id)
            nextStandaloneCol = (maxColUsed == Int.min ? nextStandaloneCol : maxColUsed) + 1
        }

        // 2. 处理可能带环或反向边未触达的连通节点
        for screen in screens where assigned[screen.id] == nil && connectedIDs.contains(screen.id) {
            let startPos = reserveFreePosition(preferredCol: nextStandaloneCol, preferredRow: nextStandaloneRow)
            recordAssigned(screen.id, at: startPos)
            placeDFS(from: screen.id)
            nextStandaloneCol = (maxColUsed == Int.min ? nextStandaloneCol : maxColUsed) + 1
        }

        // 3. 处理完全无连线的独立屏幕（按声明顺序从左往右平铺，超宽自动折行）
        for screen in screens where assigned[screen.id] == nil {
            if nextStandaloneCol >= maxCols {
                nextStandaloneCol = 0
                nextStandaloneRow += 1
            }
            let pos = reserveFreePosition(preferredCol: nextStandaloneCol, preferredRow: nextStandaloneRow)
            recordAssigned(screen.id, at: pos)
            nextStandaloneCol = pos.column + 1
        }

        // 4. 若因 `.top` / `.leading` 方向边出现负行列，将出现负坐标的自动排布节点平移到非负区域，不破坏显式锚点旁的非负子节点
        if !assigned.isEmpty {
            if explicitIDs.isEmpty {
                var minCol = 0
                var minRow = 0
                for pos in assigned.values {
                    if pos.column < minCol { minCol = pos.column }
                    if pos.row < minRow { minRow = pos.row }
                }
                if minCol < 0 || minRow < 0 {
                    let shiftCol = -minCol
                    let shiftRow = -minRow
                    for (id, pos) in assigned {
                        assigned[id] = FlowGridPosition(column: pos.column + shiftCol, row: pos.row + shiftRow)
                    }
                }
            } else {
                // Only shift connected auto-components that actually extend into negative coordinates.
                var undirectedAuto: [String: [String]] = [:]
                for (from, edges) in outgoingByID where !explicitIDs.contains(from) {
                    for edge in edges where !explicitIDs.contains(edge.toScreenID) {
                        undirectedAuto[from, default: []].append(edge.toScreenID)
                        undirectedAuto[edge.toScreenID, default: []].append(from)
                    }
                }
                var visited: Set<String> = []
                var componentsToShift: [([String], Int, Int)] = []
                for screen in screens where !explicitIDs.contains(screen.id) && !visited.contains(screen.id) {
                    var queue = [screen.id]
                    visited.insert(screen.id)
                    var comp: [String] = []
                    var minC = 0
                    var minR = 0
                    var idx = 0
                    while idx < queue.count {
                        let cur = queue[idx]
                        idx += 1
                        comp.append(cur)
                        if let pos = assigned[cur] {
                            if pos.column < minC { minC = pos.column }
                            if pos.row < minR { minR = pos.row }
                        }
                        for nb in undirectedAuto[cur] ?? [] where visited.insert(nb).inserted {
                            queue.append(nb)
                        }
                    }
                    if minC < 0 || minR < 0 {
                        componentsToShift.append((comp, -minC, -minR))
                    }
                }
                if !componentsToShift.isEmpty {
                    let shiftingSet = Set(componentsToShift.flatMap(\.0))
                    var occupiedAfterShift: Set<FlowGridPosition> = []
                    for (id, pos) in assigned where !shiftingSet.contains(id) {
                        occupiedAfterShift.insert(pos)
                    }
                    for (comp, shiftCol, shiftRow) in componentsToShift {
                        for id in comp {
                            guard let old = assigned[id] else { continue }
                            let targetCol = old.column + shiftCol
                            var targetRow = old.row + shiftRow
                            while occupiedAfterShift.contains(FlowGridPosition(column: targetCol, row: targetRow)) {
                                targetRow += 1
                            }
                            let shifted = FlowGridPosition(column: targetCol, row: targetRow)
                            occupiedAfterShift.insert(shifted)
                            assigned[id] = shifted
                        }
                    }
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
        badges.reserveCapacity(screens.count)

        for (col, group) in groupedByCol {
            let colLabel = col >= 0 ? "\(col + 1)" : "N\(-col)"
            if group.count == 1, let only = group.first {
                badges[only.id] = "\(laneNumberPrefix)-\(colLabel)"
            } else {
                let sorted = group.sorted {
                    (gridPositions[$0.id]?.row ?? 0) < (gridPositions[$1.id]?.row ?? 0)
                }
                for (idx, item) in sorted.enumerated() {
                    badges[item.id] = "\(laneNumberPrefix)-\(colLabel)\(bijectiveLetterSuffix(idx))"
                }
            }
        }
        return badges
    }

    private static func bijectiveLetterSuffix(_ index: Int) -> String {
        var n = index + 1
        var chars: [Character] = []
        while n > 0 {
            n -= 1
            chars.append(Character(UnicodeScalar(65 + (n % 26))!))
            n /= 26
        }
        return String(chars.reversed())
    }
}
