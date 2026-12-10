//
//  View+GlassEffect.swift
//  minus
//

import SwiftUI

extension View {
    /// Liquid Glass where the OS has it, a translucent material where it
    /// doesn't. `glassEffect(_:in:)` is iOS 26 only, and the app ships down to
    /// iOS 18, so every glass surface goes through here instead of calling it
    /// directly.
    ///
    /// - Parameters:
    ///   - tint: Colour laid over the glass. Pass it already at the opacity you
    ///     want (e.g. `pillColor.opacity(0.15)`); both paths use it as given.
    ///   - shape: The shape the effect is clipped to.
    func minusGlassEffect<S: Shape>(tint: Color, in shape: S) -> some View {
        modifier(MinusGlassEffect(tint: tint, shape: shape))
    }
}

private struct MinusGlassEffect<S: Shape>: ViewModifier {
    let tint: Color
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(tint).interactive(), in: shape)
        } else {
            // No refraction or specular highlight pre-26, but the blur plus the
            // tint keeps the surface reading as translucent rather than flat.
            content.background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay { shape.fill(tint) }
            }
        }
    }
}
