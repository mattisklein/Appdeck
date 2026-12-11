import AppKit
import AppdeckKit
import SwiftUI

struct ContentView: View {
  @Bindable var model: Model
  @Environment(\.openSettings) private var openSettings
  @FocusState private var searchFocus: Bool
  @State private var columns: NavigationSplitViewVisibility = .all
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      storefront
        .opacity(model.panel == .setup ? 0 : 1)
        .allowsHitTesting(model.panel != .setup && model.product == nil)
        .accessibilityHidden(model.panel == .setup || model.product != nil)
      GeometryReader { geo in
        if let app = model.product {
          let point = geo.frame(in: .named(StoreStyle.window)).origin
          ProductPage(item: app, model: model).id(app.id)
            .frame(width: geo.size.width, height: geo.size.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .transition(
              storeReveal(
                from: model.productOrigin.offsetBy(dx: -point.x, dy: -point.y),
                in: geo.size, reduceMotion: reduceMotion))
        }
      }
      .ignoresSafeArea().allowsHitTesting(model.product != nil && model.panel != .setup)
      .accessibilityHidden(model.product == nil || model.panel == .setup)
      .animation(
        reduceMotion ? .linear(duration: 0.08) : .timingCurve(0.20, 0.82, 0.22, 1, duration: 0.20),
        value: model.path)
      if model.panel == .setup {
        SetupAssistant(model: model)
          .ignoresSafeArea()
          .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
          .zIndex(2)
      }
    }
    .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: model.panel == .setup)
    .coordinateSpace(name: StoreStyle.window)
    .toolbarBackgroundVisibility(
      model.panel == .setup || model.product != nil ? .hidden : .automatic, for: .windowToolbar
    )
    .onChange(of: model.panel) { old, next in
      if old == .setup && next != .setup { model.cancelSignIn() }
    }
    .task { await model.launch() }
    .sheet(
      item: Binding(
        get: { model.panel == .setup ? nil : model.panel },
        set: { value in
          if model.panel != .setup { model.panel = value }
        })
    ) { panel in
      AccountPanel(model: model).id(model.language)
    }
  }

  private var storefront: some View {
    NavigationSplitView(columnVisibility: $columns) {
      VStack(spacing: 12) {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
          TextField(L("Search"), text: $model.query).textFieldStyle(.plain).focused($searchFocus)
          if !model.query.isEmpty {
            Button {
              model.query = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
            }.buttonStyle(.plain).accessibilityLabel(L("Clear search"))
          }
        }.padding(.horizontal, 12).padding(.vertical, 8).background(
          .quaternary, in: RoundedRectangle(cornerRadius: 8)
        ).padding(.horizontal, 12)
        List(selection: Binding(get: { model.page }, set: { model.select($0) })) {
          Section(L("Store")) {
            sidebarRow(.discover)
            sidebarRow(.charts)
          }
          Section(L("Library")) { sidebarRow(.downloads); sidebarRow(.watchlist) }
        }.listStyle(.sidebar).environment(\.defaultMinListRowHeight, 42)
        VStack(spacing: 4) {
          Button {
            openSettings()
          } label: {
            Label(L("Settings"), systemImage: "gearshape").frame(
              maxWidth: .infinity, alignment: .leading)
          }
          Divider().padding(.vertical, 4)
          Button {
            model.panel = .account
          } label: {
            HStack(spacing: 12) {
              if model.profile != nil { ProfileToken(identity: model.identity, size: 28) }
              else { Image(systemName: "person.crop.circle.fill").font(.title).foregroundStyle(.secondary) }
              Text(model.profile == nil ? L("Sign In") : model.accountDisplayName).font(.headline).lineLimit(1)
              Spacer()
              Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
          }
        }.buttonStyle(SidebarControl()).padding(.horizontal, 12).padding(.bottom, 12)
      }.frame(minWidth: 208, idealWidth: 224, maxWidth: 280)
        .navigationSplitViewColumnWidth(min: 208, ideal: 224, max: 280)
        .toolbar(removing: model.panel == .setup || model.product != nil ? .sidebarToggle : .title)
    } detail: {
      StoreNavigation(model: model).frame(minWidth: 0)
    }
    .id(model.language)
    .noInitialFocus()
    .onChange(of: model.query) {
      if !model.query.isEmpty {
        model.previewIndex = nil
        model.page = .discover
        model.path.removeAll()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .focusStoreSearch)) { _ in
      guard model.panel == nil else { return }
      columns = .all
      searchFocus = true
    }
    .task(id: model.catalogKey + [model.page.rawValue]) {
      if model.page == .discover || model.page == .charts { await model.load() }
    }
    .task(id: [model.country, model.language]) { await model.loadStudio() }
  }
  private func sidebarRow(_ page: Page) -> some View {
    let color: Color = page == .discover ? .indigo : page == .charts ? .orange : page == .watchlist ? .purple : .teal
    return HStack(spacing: 12) {
      Image(systemName: page.symbol).font(.system(size: 16, weight: .semibold))
        .foregroundStyle(color).frame(width: 28, height: 28)
        .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
      Text(L(page.rawValue)).font(.system(size: 15, weight: .medium))
    }.padding(.vertical, 4).tag(page)
  }

}

private struct SidebarControl: ButtonStyle {
  @State private var hovered = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.padding(8).contentShape(Rectangle())
      .background(
        .primary.opacity(configuration.isPressed ? 0.12 : hovered ? 0.06 : 0),
        in: RoundedRectangle(cornerRadius: 8)
      )
      .onHover { hovered = $0 }
  }
}
