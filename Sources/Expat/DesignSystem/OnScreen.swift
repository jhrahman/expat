import SwiftUI

extension View {
    /// Calls `change` as this view comes into and goes out of sight, so that anything which costs
    /// processor time runs only while somebody can see it. `onAppear` alone misses a closed popover.
    func onScreen(_ change: @escaping (Bool) -> Void) -> some View {
        background(OnScreenReporter(change: change).frame(width: 0, height: 0))
    }
}

private struct OnScreenReporter: NSViewRepresentable {
    let change: (Bool) -> Void

    func makeNSView(context: Context) -> Reporter { Reporter(change: change) }
    func updateNSView(_ view: Reporter, context: Context) {}
    static func dismantleNSView(_ view: Reporter, coordinator: ()) { view.report(false) }

    final class Reporter: NSView {
        private let change: (Bool) -> Void
        private var visible = false
        private var observer: NSObjectProtocol?

        init(change: @escaping (Bool) -> Void) {
            self.change = change
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            if let window {
                observer = NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
                ) { [weak self] _ in self?.check() }
            }
            check()
        }

        private func check() { report(window?.occlusionState.contains(.visible) == true) }

        func report(_ now: Bool) {
            guard now != visible else { return }
            visible = now
            change(now)
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            if visible { change(false) }
        }
    }
}
