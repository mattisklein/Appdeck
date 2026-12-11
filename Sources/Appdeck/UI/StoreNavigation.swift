import AppKit
import AppdeckKit
import SwiftUI

/// The catalog stays mounted so the return transition lands on the original row and scroll position.
struct StoreNavigation: View {
  @Bindable var model: Model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { geo in
      ZStack {
        Group {
          if model.page == .downloads {
            DownloadsView(model: model)
          } else if model.page == .watchlist {
            WatchlistView(model: model)
          } else {
            CatalogPage(model: model)
          }
        }
        .id(model.page)
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8))) // grid: ok subtle tab change
        .allowsHitTesting(model.path.isEmpty).accessibilityHidden(!model.path.isEmpty)
        if model.path.contains(.studio) {
          CollectionPage(model: model)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
            .allowsHitTesting(model.path.last == .studio).accessibilityHidden(
              model.path.last != .studio
            )
            .transition(
              storeReveal(from: model.collectionOrigin, in: geo.size, reduceMotion: reduceMotion)
            ).zIndex(1)
        }
      }.animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.page)
        .frame(width: geo.size.width, height: geo.size.height)
        .coordinateSpace(name: StoreStyle.canvas).clipped()
        .animation(
          reduceMotion
            ? .linear(duration: 0.08) : .timingCurve(0.20, 0.82, 0.22, 1, duration: 0.20),
          value: model.path)
    }
    .toolbar(removing: .title)
    .toolbar {
      if model.path.last == .studio && model.panel == nil {
        ToolbarItem(placement: .navigation) {
          Button {
            model.back()
          } label: {
            Label(L("Back"), systemImage: "chevron.left")
          }
          .help(L("Back")).keyboardShortcut(.cancelAction)
        }
      }
    }

  }

}

func storeReveal(from rect: CGRect, in size: CGSize, reduceMotion: Bool) -> AnyTransition {
  guard !reduceMotion, size.width > 0, size.height > 0 else { return .opacity }
  let viewport = CGRect(origin: .zero, size: size)
  let visible = viewport.intersection(rect)
  let origin =
    visible.isNull || visible.width < 2 || visible.height < 2
    ? CGRect(
      x: size.width * 0.38, y: size.height * 0.36, width: size.width * 0.24,
      height: size.height * 0.24) : visible
  return .modifier(
    active: CardReveal(progress: 0, origin: origin, size: size),
    identity: CardReveal(progress: 1, origin: origin, size: size))
}

private struct CardReveal: AnimatableModifier {
  var progress: CGFloat
  let origin: CGRect
  let size: CGSize
  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func body(content: Content) -> some View {
    let p = min(1, max(0, progress))
    let scale = max(0.92, origin.width / size.width)
    let remaining = 1 - p
    let box = CGRect(
      x: origin.minX * remaining, y: origin.minY * remaining,
      width: origin.width * remaining + size.width * p,
      height: origin.height * remaining + size.height * p)
    content
      .scaleEffect(scale + (1 - scale) * p, anchor: .topLeading)
      .offset(x: box.minX, y: box.minY)  // grid: ok follows the tapped view in window coordinates
      .mask(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 16 * remaining)
          .frame(width: box.width, height: box.height)
          .offset(x: box.minX, y: box.minY)  // grid: ok animated card aperture
      }
      .opacity(min(1, p * 2.7))
  }
}
