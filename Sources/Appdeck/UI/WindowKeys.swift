import AppKit
import SwiftUI

/// SwiftUI and embedded AppKit views share these window-scoped navigation keys.
struct WindowKeys: NSViewRepresentable {
  let handle: (UInt16) -> Bool

  func makeNSView(context: Context) -> Monitor { Monitor() }
  func updateNSView(_ view: Monitor, context: Context) { view.handle = handle }
  static func dismantleNSView(_ view: Monitor, coordinator: ()) { view.remove() }

  final class Monitor: NSView {
    var handle: ((UInt16) -> Bool)?
    private var token: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      remove()
      guard let window else { return }
      token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
        [weak self, weak window] event in
        guard let self, let window, window.isKeyWindow, event.window === window,
          window.attachedSheet == nil, !(window.firstResponder is NSTextView),
          event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        else { return event }
        return self.handle?(event.keyCode) == true ? nil : event
      }
    }

    func remove() {
      if let token {
        NSEvent.removeMonitor(token)
        self.token = nil
      }
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}
