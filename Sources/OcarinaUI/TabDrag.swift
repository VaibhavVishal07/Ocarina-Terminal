import SwiftUI

/// Where a dragged tab would land.
struct TabDrop: Equatable {
    var isPinned: Bool
    /// Its place among the tabs on that side of the line, without itself.
    var index: Int
}

/// A tab in the hand.
struct TabDrag: Equatable {
    let id: UUID
    var location: CGPoint
    var drop: TabDrop

    enum Axis { case down, across }

    /// Reads a landing place off where everything is drawn.
    ///
    /// `line` is the divider between pinned tabs and the rest. Crossing it is
    /// what pins a tab and what unpins it.
    static func drop(
        of id: UUID, at point: CGPoint, line: CGRect, axis: Axis,
        tabs: [(id: UUID, isPinned: Bool)], frames: [UUID: CGRect]
    ) -> TabDrop {
        let isPinned = axis == .down ? point.y < line.midY : point.x < line.midX
        let index = tabs.filter { tab in
            guard tab.id != id, tab.isPinned == isPinned, let frame = frames[tab.id]
            else { return false }
            // The tiles down the side are a grid, read a row at a time.
            if axis == .down, isPinned {
                if point.y > frame.maxY { return true }
                return point.y >= frame.minY && point.x > frame.midX
            }
            return axis == .down ? point.y > frame.midY : point.x > frame.midX
        }.count
        return TabDrop(isPinned: isPinned, index: index)
    }
}

struct TabFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct DividerFrame: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}
