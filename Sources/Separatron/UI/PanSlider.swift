import AppKit
import SwiftUI

/// The pan slider, -1 (left) ... 1 (right). A double-click puts it back in the center.
/// A SwiftUI Slider takes the mouse, so a tap gesture on it never fires: this is an NSSlider.
struct PanSlider: NSViewRepresentable {
    @Binding var value: Double

    func makeNSView(context: Context) -> CenteringSlider {
        let slider = CenteringSlider(value: value, minValue: -1, maxValue: 1,
                                     target: context.coordinator, action: #selector(Coordinator.moved(_:)))
        slider.isContinuous = true
        slider.onDoubleClick = { [coordinator = context.coordinator] in coordinator.center() }
        return slider
    }

    func updateNSView(_ slider: CenteringSlider, context: Context) {
        context.coordinator.value = $value
        if slider.doubleValue != value { slider.doubleValue = value }
    }

    func makeCoordinator() -> Coordinator { Coordinator(value: $value) }

    final class Coordinator: NSObject {
        var value: Binding<Double>

        init(value: Binding<Double>) { self.value = value }

        @objc func moved(_ sender: NSSlider) { value.wrappedValue = sender.doubleValue }

        func center() { value.wrappedValue = 0 }
    }
}

final class CenteringSlider: NSSlider {
    var onDoubleClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            doubleValue = 0
            onDoubleClick?()
        } else {
            super.mouseDown(with: event)
        }
    }
}
