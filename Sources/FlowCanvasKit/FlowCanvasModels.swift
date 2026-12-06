import CoreGraphics
import Foundation

internal func flowSanitizeNonNegative(_ value: CGFloat, fallback: CGFloat) -> CGFloat {
    value.isFinite ? max(0, value) : fallback
}

internal func flowSanitizeSize(_ size: CGSize, fallback: CGSize) -> CGSize {
    CGSize(
        width: flowSanitizeNonNegative(size.width, fallback: fallback.width),
        height: flowSanitizeNonNegative(size.height, fallback: fallback.height)
    )
}

internal func flowSanitizePoint(_ point: CGPoint, fallback: CGPoint = .zero) -> CGPoint {
    CGPoint(
        x: point.x.isFinite ? point.x : fallback.x,
        y: point.y.isFinite ? point.y : fallback.y
    )
}

public struct FlowCanvasLane: Identifiable, Hashable, Sendable {
    public let id: String
    public let indexNumber: Int
    public let shortTitle: String
    public let title: String
    public let subtitle: String
    public let headerOrigin: CGPoint

    public init(
        id: String,
        indexNumber: Int,
        shortTitle: String,
        title: String,
        subtitle: String,
        headerOrigin: CGPoint
    ) {
        self.id = id
        self.indexNumber = indexNumber
        self.shortTitle = shortTitle
        self.title = title
        self.subtitle = subtitle
        self.headerOrigin = headerOrigin
    }
}

public struct FlowCanvasNode: Identifiable, Hashable, Sendable {
    public static let defaultViewportSize = CGSize(width: 393, height: 852)
    public static let defaultHeaderHeight: CGFloat = 58
    public static let defaultCardPadding: CGFloat = 14

    public let id: String
    public let laneID: String
    public let badge: String
    public let title: String
    public let subtitle: String
    public let origin: CGPoint
    public let viewportSize: CGSize
    public let headerHeight: CGFloat
    public let cardPadding: CGFloat

    public init(
        id: String,
        laneID: String,
        badge: String,
        title: String,
        subtitle: String,
        origin: CGPoint,
        viewportSize: CGSize = Self.defaultViewportSize,
        headerHeight: CGFloat = Self.defaultHeaderHeight,
        cardPadding: CGFloat = Self.defaultCardPadding
    ) {
        self.id = id
        self.laneID = laneID
        self.badge = badge
        self.title = title
        self.subtitle = subtitle
        self.origin = flowSanitizePoint(origin)
        self.viewportSize = flowSanitizeSize(viewportSize, fallback: Self.defaultViewportSize)
        self.headerHeight = flowSanitizeNonNegative(headerHeight, fallback: Self.defaultHeaderHeight)
        self.cardPadding = flowSanitizeNonNegative(cardPadding, fallback: Self.defaultCardPadding)
    }

    public var cardSize: CGSize {
        CGSize(
            width: viewportSize.width + cardPadding * 2,
            height: headerHeight + viewportSize.height + cardPadding * 2
        )
    }

    public var cardFrame: CGRect {
        CGRect(origin: origin, size: cardSize)
    }

    public var viewportFrameInCanvas: CGRect {
        CGRect(
            x: origin.x + cardPadding,
            y: origin.y + headerHeight + cardPadding,
            width: viewportSize.width,
            height: viewportSize.height
        )
    }
}

public enum FlowAnchorSide: String, Hashable, Sendable {
    case top
    case bottom
    case leading
    case trailing
}

public struct FlowTransitionPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let shortActionLabel: String

    public init(id: String, title: String, shortActionLabel: String) {
        self.id = id
        self.title = title
        self.shortActionLabel = shortActionLabel
    }
}

public struct FlowCanvasEdge: Identifiable, Hashable, Sendable {
    public let id: String
    public let laneID: String
    public let fromNodeID: String
    public let fromSide: FlowAnchorSide
    public let toNodeID: String
    public let toSide: FlowAnchorSide
    public let trigger: String
    public let presetID: String

    public init(
        id: String,
        laneID: String,
        fromNodeID: String,
        fromSide: FlowAnchorSide,
        toNodeID: String,
        toSide: FlowAnchorSide,
        trigger: String,
        presetID: String
    ) {
        self.id = id
        self.laneID = laneID
        self.fromNodeID = fromNodeID
        self.fromSide = fromSide
        self.toNodeID = toNodeID
        self.toSide = toSide
        self.trigger = trigger
        self.presetID = presetID
    }
}

public struct FlowCanvasGraph: Sendable, Equatable {
    public let title: String
    public let canvasSize: CGSize
    public let lanes: [FlowCanvasLane]
    public let nodes: [FlowCanvasNode]
    public let edges: [FlowCanvasEdge]
    public let presets: [FlowTransitionPreset]
    public let defaultInitialLaneID: String?

    public init(
        title: String = "UI/UX Flow",
        canvasSize: CGSize,
        lanes: [FlowCanvasLane],
        nodes: [FlowCanvasNode],
        edges: [FlowCanvasEdge] = [],
        presets: [FlowTransitionPreset] = [],
        defaultInitialLaneID: String? = nil
    ) {
        self.title = title
        self.canvasSize = canvasSize
        self.lanes = lanes
        self.nodes = nodes
        self.edges = edges
        self.presets = presets
        self.defaultInitialLaneID = defaultInitialLaneID
    }

    public func lane(for id: String) -> FlowCanvasLane? {
        lanes.first { $0.id == id }
    }

    public func boundingRect(forLaneID laneID: String?) -> CGRect {
        let filtered = laneID == nil ? nodes : nodes.filter { $0.laneID == laneID }
        guard var union = filtered.first?.cardFrame else {
            return CGRect(x: 0, y: 0, width: 1600, height: 1200)
        }
        for node in filtered.dropFirst() {
            union = union.union(node.cardFrame)
        }
        if let laneID, let lane = lane(for: laneID) {
            let headerRect = CGRect(origin: lane.headerOrigin, size: CGSize(width: 1400, height: 100))
            union = union.union(headerRect)
        } else if let firstHeader = lanes.first?.headerOrigin {
            union = union.union(CGRect(origin: firstHeader, size: CGSize(width: 1400, height: 100)))
        }
        return union.insetBy(dx: -110, dy: -110)
    }
}

public struct FlowCanvasLaunchOptions: Sendable, Equatable {
    public let launchFlags: [String]
    public let laneFlags: [String]
    public let dumpNodeFlags: [String]

    public init(
        launchFlags: [String] = ["--flow-canvas"],
        laneFlags: [String] = ["--flow-lane"],
        dumpNodeFlags: [String] = ["--flow-dump-node"]
    ) {
        self.launchFlags = launchFlags
        self.laneFlags = laneFlags
        self.dumpNodeFlags = dumpNodeFlags
    }

    public func isRequested(in arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        arguments.contains { launchFlags.contains($0) }
    }

    public func requestedInitialLaneID(
        defaultLaneID: String?,
        in arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> String? {
        guard let idx = arguments.firstIndex(where: { laneFlags.contains($0) }),
              idx + 1 < arguments.count else {
            return defaultLaneID
        }
        let value = arguments[idx + 1]
        return value == "all" ? nil : value
    }

    public func dumpNodeRequest(
        in arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> (nodeID: String, outputPath: String)? {
        guard let idx = arguments.firstIndex(where: { dumpNodeFlags.contains($0) }),
              idx + 2 < arguments.count else {
            return nil
        }
        return (arguments[idx + 1], arguments[idx + 2])
    }
}

public struct FlowStageClock: Sendable, Equatable {
    public let layerSpeed: Float

    public init(layerSpeed: Float = 1.0) {
        self.layerSpeed = layerSpeed
    }

    public func scaledMilliseconds(_ baseMilliseconds: Int) -> Int {
        let factor = Double(max(layerSpeed, 0.1))
        return max(20, Int((Double(baseMilliseconds) / factor).rounded()))
    }

    public func sleep(milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(scaledMilliseconds(milliseconds)))
    }
}
