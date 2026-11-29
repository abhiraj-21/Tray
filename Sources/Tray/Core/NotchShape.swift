import SwiftUI

/// The notch silhouette: square against the top screen edge with small concave
/// flares, and rounded bottom corners.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let t = min(topRadius, rect.height / 2)
        let b = min(bottomRadius, max(0, (rect.height - t) / 1), rect.width / 2 - t)

        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t),
                       control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t + b, y: rect.maxY),
                       control: CGPoint(x: rect.minX + t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - t, y: rect.maxY - b),
                       control: CGPoint(x: rect.maxX - t, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Open path that follows the bottom of `NotchShape`: it begins where the bottom-left rounded corner
/// starts, runs along the bottom edge and ends where the bottom-right corner finishes. Trimming it from
/// 0 to `p` therefore fills the bottom edge left to right in proportion to `p`.
///
/// `inset` keeps a stroke of width `2 * inset` entirely inside the notch silhouette.
struct NotchBottomEdge: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var inset: CGFloat = 1.25

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // Same geometry as `NotchShape`, so the stroke hugs the outline exactly.
        let t = min(topRadius, rect.height / 2)
        let b = min(bottomRadius, max(0, (rect.height - t) / 1), rect.width / 2 - t)
        let left = rect.minX + t + inset
        let right = rect.maxX - t - inset
        let bottom = rect.maxY - inset

        var p = Path()
        p.move(to: CGPoint(x: left, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: left + b, y: bottom),
                       control: CGPoint(x: left, y: bottom))
        p.addLine(to: CGPoint(x: right - b, y: bottom))
        p.addQuadCurve(to: CGPoint(x: right, y: rect.maxY - b),
                       control: CGPoint(x: right, y: bottom))
        return p
    }
}
