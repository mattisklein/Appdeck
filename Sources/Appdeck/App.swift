import AppKit
import AppdeckKit
import SwiftUI

@main
struct AppdeckApp: App {
  @State private var model = Model()
  var body: some Scene {
    Window("Appdeck", id: "store") {
      ContentView(model: model)
        .onAppear { _ = AppUpdates.shared }
        .environment(
          \.locale,
          Locale(
            identifier: model.language == "system"
              ? Locale.preferredLanguages.first ?? "en" : model.language)
        )
        .frame(minWidth: 680, minHeight: 520)
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in model.stopForTermination() }
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
          model.refreshFiles()
          Task { await model.inspect() }
        }
    }
    .defaultSize(width: 1180, height: 740)
    .commands {
      CommandGroup(after: .appInfo) {
        Button(L("Check for Appdeck updates…")) { AppUpdates.shared.check() }
      }
      CommandGroup(after: .newItem) {
        Button(L("Import IPAs…")) { model.importIPAs() }.keyboardShortcut("o")
      }
      SidebarCommands()
      CommandMenu(L("Store")) {
        Button(L("Back")) { model.back() }.keyboardShortcut("[")
          .disabled(model.panel != nil || model.path.isEmpty)
        Button(L("Search")) {
          NotificationCenter.default.post(name: .focusStoreSearch, object: nil)
        }.keyboardShortcut("f")
        ForEach(Array(Page.allCases.enumerated()), id: \.offset) { i, page in
          Button(L(page.rawValue)) { model.select(page) }.keyboardShortcut(
            KeyEquivalent(Character(String(i + 1))))
        }
        Divider()
        Button(L("Refresh")) {
          Task {
            await model.load(force: true)
            model.refreshFiles()
          }
        }.keyboardShortcut("r")
        Button(L("Account")) { model.panel = .account }
        Button(L("Setup Assistant")) { model.showWizard(.welcome) }
      }
    }
    Settings {
      PreferencesPanel(model: model).id(model.language)
        .environment(\.locale, Locale(identifier: InterfaceLanguage.current))
    }.windowResizability(.contentSize)

  }
}
extension Notification.Name { static let focusStoreSearch = Self("Appdeck.FocusStoreSearch") }
