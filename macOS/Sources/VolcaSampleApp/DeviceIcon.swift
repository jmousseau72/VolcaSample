import SwiftUI

/// A small Volca: its case, a big knob, two rows of small ones, and the step keys along the bottom.
/// Drawn on an 18 × 12 grid in the color around it, like the symbols beside it.
struct DeviceIcon: View {
    var body: some View {
        Canvas { context, size in
            let unit = size.width / Theme.Layout.deviceIcon.width
            func dot(_ x: CGFloat, _ y: CGFloat, _ diameter: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: (x - diameter / 2) * unit, y: (y - diameter / 2) * unit, width: diameter * unit, height: diameter * unit))
            }
            var solid = dot(4.75, 4.5, 2.75)
            for x in [9.25, 11.5, 13.75] { solid.addPath(dot(x, 4.5, 1.25)) }
            for x in stride(from: 3.5, through: 13.5, by: 2.5) {
                solid.addPath(Path(roundedRect: CGRect(x: x * unit, y: 7.5 * unit, width: 1.25 * unit, height: 2 * unit), cornerRadius: 0.5 * unit))
            }
            context.fill(solid, with: .foreground)
            let line = 1.25 * unit
            let body = CGRect(origin: .zero, size: size).insetBy(dx: line / 2, dy: line / 2)
            context.stroke(Path(roundedRect: body, cornerRadius: 2 * unit), with: .foreground, lineWidth: line)
        }
        .frame(width: Theme.Layout.deviceIcon.width, height: Theme.Layout.deviceIcon.height)
    }
}
