import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where a window dragged to a screen edge snaps, from where the pointer is.
/// Pure math in Accessibility coordinates (origin at the main screen's
/// top-left, y down), like `WindowLayout`.
///
/// | Pointer at | Snaps to |
/// |---|---|
/// | left or right edge | that half |
/// | top edge | the whole screen |
/// | a corner (within `cornerSize` of it, along either edge) | that quarter |
/// | bottom edge | the third under the pointer |
public enum DragSnap {
    /// How close to an edge the pointer has to be, in points.
    public static let edgeThreshold: CGFloat = 6
    /// How far along an edge a corner reaches, in points.
    public static let cornerSize: CGFloat = 80

    /// The layout for a drop at `point` on a display whose whole frame is
    /// `screen`. Nil when the pointer isn't at an edge.
    public static func action(at point: CGPoint, screen: CGRect) -> WindowAction? {
        guard screen.width > 0, screen.height > 0 else { return nil }
        // The pointer stops one point short of maxX and maxY.
        let nearLeft = point.x <= screen.minX + edgeThreshold
        let nearRight = point.x >= screen.maxX - 1 - edgeThreshold
        let nearTop = point.y <= screen.minY + edgeThreshold
        let nearBottom = point.y >= screen.maxY - 1 - edgeThreshold
        guard nearLeft || nearRight || nearTop || nearBottom else { return nil }

        let leftEnd = point.x <= screen.minX + cornerSize
        let rightEnd = point.x >= screen.maxX - 1 - cornerSize
        let topEnd = point.y <= screen.minY + cornerSize
        let bottomEnd = point.y >= screen.maxY - 1 - cornerSize

        if (nearLeft && topEnd) || (nearTop && leftEnd) { return .topLeft }
        if (nearRight && topEnd) || (nearTop && rightEnd) { return .topRight }
        if (nearLeft && bottomEnd) || (nearBottom && leftEnd) { return .bottomLeft }
        if (nearRight && bottomEnd) || (nearBottom && rightEnd) { return .bottomRight }
        if nearLeft { return .leftHalf }
        if nearRight { return .rightHalf }
        if nearTop { return .maximize }
        // Bottom edge: thirds, by where along it the pointer is.
        let fraction = (point.x - screen.minX) / screen.width
        switch fraction {
        case ..<(1.0 / 3): return .leftThird
        case ..<(2.0 / 3): return .centerThird
        default: return .rightThird
        }
    }

    /// Whether a window that was at `start` and is now at `now` is being
    /// moved (not resized, not standing still).
    public static func isMove(from start: CGRect, to now: CGRect) -> Bool {
        let sameSize = abs(start.width - now.width) <= 1 && abs(start.height - now.height) <= 1
        let moved = abs(start.minX - now.minX) >= 1 || abs(start.minY - now.minY) >= 1
        return sameSize && moved
    }

    /// Whether the window changed size, so the drag is a resize.
    public static func isResize(from start: CGRect, to now: CGRect) -> Bool {
        abs(start.width - now.width) > 1 || abs(start.height - now.height) > 1
    }

    /// The display under `point`: the one whose frame contains it, or the
    /// nearest one. Nil only when there are no displays.
    public static func displayIndex(at point: CGPoint, among displays: [Display]) -> Int? {
        if let index = displays.firstIndex(where: { $0.frame.contains(point) }) { return index }
        func distance(_ display: Display) -> CGFloat {
            let dx = max(display.frame.minX - point.x, 0, point.x - display.frame.maxX)
            let dy = max(display.frame.minY - point.y, 0, point.y - display.frame.maxY)
            return dx * dx + dy * dy
        }
        return displays.indices.min { distance(displays[$0]) < distance(displays[$1]) }
    }
}
