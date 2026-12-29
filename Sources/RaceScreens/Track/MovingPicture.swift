import AppKit
import SwiftUI

/// Pictures that are drawn once and then moved by Core Animation, so the app has
/// nothing to do for each frame. Drawing the frames ourselves cost far more, see
/// docs/processor-use.md.
@MainActor
struct PictureMaker: Equatable {
    var look: Look
    var isDark: Bool
    var scale: CGFloat

    /// A layer with a picture.
    func layer(_ frame: CGRect, draw: @escaping (GraphicsContext, CGSize) -> Void) -> CALayer {
        let canvas = Canvas { draw($0, $1) }
            .frame(width: frame.width, height: frame.height)
            .environment(\.colorScheme, isDark ? .dark : .light)
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = scale
        let layer = CALayer()
        layer.frame = frame
        layer.contentsScale = scale
        layer.contents = renderer.cgImage
        return layer
    }
}

extension CALayer {
    /// Moves without an end: from the start again, or there and back.
    func move(_ property: String, to value: CGFloat, seconds: Double, andBack: Bool = false) {
        let animation = CABasicAnimation(keyPath: property)
        animation.fromValue = 0
        animation.toValue = value
        animation.duration = seconds
        animation.autoreverses = andBack
        animation.timingFunction = CAMediaTimingFunction(name: andBack ? .easeInEaseOut : .linear)
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(
            minimum: 15, maximum: Motion.framesPerSecond, preferred: Motion.framesPerSecond)
        add(animation, forKey: property)
    }

    /// Stops where it is, and goes on from there.
    var isPaused: Bool {
        get { speed == 0 }
        set {
            guard newValue != isPaused else { return }
            if newValue {
                let now = convertTime(CACurrentMediaTime(), from: nil)
                speed = 0
                timeOffset = now
            } else {
                let stopped = timeOffset
                speed = 1
                timeOffset = 0
                beginTime = 0
                beginTime = convertTime(CACurrentMediaTime(), from: nil) - stopped
            }
        }
    }
}
