import AppdeckKit
import SwiftUI

struct ScreenshotViewer: View {
  let urls: [URL]
  @Binding var selection: Int?
  let name: String
  @State private var command = ZoomCommand()
  @State private var image: NSImage?
  @State private var failed = false
  @State private var displayedURL: URL?
  private var index: Int { min(max(0, selection ?? 0), max(0, urls.count - 1)) }

  var body: some View {
    VStack(spacing: 8) {
      HStack(spacing: 12) {
        Text(name).font(.headline).lineLimit(1)
        Text("\(index + 1) / \(urls.count)").monospacedDigit().foregroundStyle(.secondary)
        Spacer()
        Button { move(-1) } label: { Image(systemName: "chevron.left") }
          .disabled(index == 0).accessibilityLabel(L("Previous screenshot"))
        Button { move(1) } label: { Image(systemName: "chevron.right") }
          .disabled(index + 1 >= urls.count).accessibilityLabel(L("Next screenshot"))
        ControlGroup {
          Button { command = ZoomCommand(factor: 1 / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }.accessibilityLabel(L("Zoom out")).help(L("Zoom out"))
          Button { command = ZoomCommand(factor: 1.5) } label: { Image(systemName: "plus.magnifyingglass") }.accessibilityLabel(L("Zoom in")).help(L("Zoom in"))
          Button { command = ZoomCommand(factor: 0) } label: { Image(systemName: "arrow.down.right.and.arrow.up.left") }.accessibilityLabel(L("Fit to window")).help(L("Fit to window"))
        }
        Button(L("Done")) { selection = nil }.keyboardShortcut(.cancelAction)
      }.controlSize(.large)
      ZStack {
        ZoomCanvas(url: urls[index], image: displayedURL == urls[index] ? image : nil, command: command, move: move)
        if displayedURL != urls[index] || image == nil {
          if failed { ContentUnavailableView(L("Preview unavailable"), systemImage: "photo") }
          else { ProgressView() }
        }
      }
    }.padding(.horizontal, 20).padding(.top, 44).padding(.bottom, 16)
      .background(Color(nsColor: .windowBackgroundColor))
      .task(id: urls[index]) {
        let url = urls[index]
        failed = false
        let large = storeArtworkURL(url, pixels: 2560)
        let cache = StoreImages.shared
        let first = [large, storeArtworkURL(url, pixels: 1000), url, storeArtworkURL(url, pixels: 600)]
          .compactMap { cache.images.object(forKey: $0 as NSURL) }.first
        if let first {
          image = first
          displayedURL = url
        } else if let thumbnail = try? await cache.image(for: url), !Task.isCancelled {
          image = thumbnail
          displayedURL = url
        }
        guard !Task.isCancelled else { return }
        do {
          let full = try await cache.image(for: large)
          try Task.checkCancellation()
          image = full
          displayedURL = url
        } catch {
          guard !Task.isCancelled, displayedURL != url || image == nil else { return }
          failed = true
          image = nil
          displayedURL = url
        }
      }
  }

  private func move(_ step: Int) {
    guard let current = selection, urls.indices.contains(current + step) else { return }
    selection = current + step
  }
}

private struct ZoomCommand {
  let id = UUID()
  var factor: CGFloat = 0
}

private struct ZoomCanvas: NSViewRepresentable {
  let url: URL
  let image: NSImage?
  let command: ZoomCommand
  let move: (Int) -> Void

  func makeNSView(context: Context) -> Canvas {
    let scroll = Canvas()
    scroll.drawsBackground = false
    scroll.hasHorizontalScroller = true
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.allowsMagnification = true
    scroll.minMagnification = 1
    scroll.maxMagnification = 8
    scroll.documentView = scroll.picture
    scroll.picture.imageScaling = .scaleProportionallyUpOrDown
    let click = NSClickGestureRecognizer(target: scroll, action: #selector(Canvas.doubleClick(_:)))
    click.numberOfClicksRequired = 2
    scroll.addGestureRecognizer(click)
    scroll.addGestureRecognizer(NSPanGestureRecognizer(target: scroll, action: #selector(Canvas.panImage(_:))))
    return scroll
  }
  func updateNSView(_ scroll: Canvas, context: Context) {
    scroll.move = move
    if scroll.resource != url {
      scroll.magnification = 1
      scroll.resource = url
    }
    if scroll.picture.image !== image {
      scroll.picture.image = image
      scroll.needsLayout = true
    }
    if scroll.applied != command.id {
      scroll.applied = command.id
      let bounds = scroll.contentView.bounds
      scroll.zoom(command.factor, at: NSPoint(x: bounds.midX, y: bounds.midY))
    }
  }

  final class Canvas: NSScrollView {
    let picture = NSImageView()
    var resource: URL?
    var applied: UUID?
    var move: ((Int) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let window { DispatchQueue.main.async { [weak self] in if let self, self.window === window { window.makeFirstResponder(self) } } }
    }
    override func layout() {
      super.layout()
      let visible = contentView.bounds.size
      let size = CGSize(width: visible.width * magnification, height: visible.height * magnification)
      if abs(picture.frame.width - size.width) > 1 || abs(picture.frame.height - size.height) > 1 {
        picture.setFrameSize(size)
      }
    }
    override func keyDown(with event: NSEvent) {
      switch event.keyCode {
      case 123: move?(-1)
      case 124: move?(1)
      default: super.keyDown(with: event)
      }
    }
    func zoom(_ factor: CGFloat, at point: NSPoint) {
      let target = factor == 0 ? 1 : min(maxMagnification, max(minMagnification, magnification * factor))
      setMagnification(target, centeredAt: point)
    }
    @objc func doubleClick(_ sender: NSClickGestureRecognizer) {
      zoom(magnification > 1.01 ? 0 : 2, at: sender.location(in: contentView))
    }
    @objc func panImage(_ sender: NSPanGestureRecognizer) {
      guard magnification > 1, sender.state == .changed else { return }
      let movement = sender.translation(in: contentView)
      sender.setTranslation(.zero, in: contentView)
      let bounds = contentView.bounds.offsetBy(dx: -movement.x, dy: -movement.y)
      contentView.scroll(to: contentView.constrainBoundsRect(bounds).origin)
      reflectScrolledClipView(contentView)
    }
    override func accessibilityValue() -> Any? {
      Double(magnification).formatted(.percent.precision(.fractionLength(0)))
    }
    override func scrollWheel(with event: NSEvent) {
      let delta = event.scrollingDeltaY
      guard delta != 0, abs(delta) >= abs(event.scrollingDeltaX), !event.modifierFlags.contains(.shift) else {
        super.scrollWheel(with: event)
        return
      }
      guard event.momentumPhase.isEmpty else { return }
      let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.012 : 0.15
      let factor = exp(min(0.5, max(-0.5, delta * sensitivity)))
      zoom(factor, at: contentView.convert(event.locationInWindow, from: nil))
    }
  }
}
