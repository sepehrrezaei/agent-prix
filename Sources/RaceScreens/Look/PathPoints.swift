import SwiftUI

/// Short ways to write a drawing as a list of points.
extension Path {
    mutating func move(_ x: CGFloat, _ y: CGFloat) {
        move(to: CGPoint(x: x, y: y))
    }

    mutating func line(_ x: CGFloat, _ y: CGFloat) {
        addLine(to: CGPoint(x: x, y: y))
    }

    mutating func curve(_ x: CGFloat, _ y: CGFloat, bend bendX: CGFloat, _ bendY: CGFloat) {
        addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: bendX, y: bendY))
    }
}
