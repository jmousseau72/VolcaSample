import SwiftUI

/// A slider drawn as a dot on a lane: 2 pt ink for the filled part, 1 pt for the rest.
struct DotSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    /// Where the fill starts. The left end unless given.
    var origin: Double?
    let label: String
    let valueText: String
    /// Double-clicking the thumb returns here.
    var reset: Double?

    @Environment(\.controlSize) private var controlSize

    private var diameter: CGFloat { controlSize == .small ? Theme.Layout.smallSliderThumb : Theme.Layout.sliderThumb }
    private var increment: Double { step ?? (range.upperBound - range.lowerBound) / 100 }

    private func fraction(_ value: Double) -> CGFloat {
        guard range.upperBound > range.lowerBound else { return 0 }
        return CGFloat((min(range.upperBound, max(range.lowerBound, value)) - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    private func set(_ next: Double) {
        let stepped = step.map { ((next - range.lowerBound) / $0).rounded() * $0 + range.lowerBound } ?? next
        value = min(range.upperBound, max(range.lowerBound, stepped))
    }

    var body: some View {
        GeometryReader { geometry in
            let travel = max(1, geometry.size.width - diameter)
            let radius = diameter / 2
            let thumb = radius + travel * fraction(value)
            let start = origin.map { radius + travel * fraction($0) } ?? 0
            ZStack(alignment: .leading) {
                LaneRule()
                Rectangle().fill(Theme.ink)
                    .frame(width: abs(thumb - start), height: Theme.Stroke.strong)
                    .offset(x: min(thumb, start))
                Circle().fill(Theme.ink)
                    .frame(width: diameter, height: diameter)
                    .focusRing(Circle())
                    .offset(x: thumb - radius)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                set(range.lowerBound + Double((drag.location.x - radius) / travel) * (range.upperBound - range.lowerBound))
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { if let reset { value = reset } })
        }
        .frame(height: controlSize == .small ? Theme.Layout.smallSlider : Theme.Layout.target)
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .left, .down: set(value - increment)
            case .right, .up: set(value + increment)
            @unknown default: break
            }
        }
        // VoiceOver meets a standard slider with this name and value.
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { set($0) }), in: range, step: increment) { Text(label) }
                .accessibilityLabel(label)
                .accessibilityValue(valueText)
        }
    }
}
