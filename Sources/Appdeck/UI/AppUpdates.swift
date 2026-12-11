import AppdeckKit
import Sparkle
import SwiftUI

@MainActor final class AppUpdates {
  static let shared = AppUpdates()
  let controller = SPUStandardUpdaterController(
    startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
  func check() { controller.checkForUpdates(nil) }
}

struct AppUpdatePreferences: View {
  private let updates = AppUpdates.shared
  @State private var automatic = AppUpdates.shared.controller.updater.automaticallyChecksForUpdates
  @State private var downloads = AppUpdates.shared.controller.updater.automaticallyDownloadsUpdates
  var body: some View {
    Form {
      Section(L("Appdeck updates")) {
        LabeledContent(
          L("Installed version"),
          value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "—")
        Toggle(L("Check for updates automatically"), isOn: $automatic)
          .onChange(of: automatic) {
            updates.controller.updater.automaticallyChecksForUpdates = automatic
          }
        Toggle(L("Download updates automatically"), isOn: $downloads)
          .disabled(!automatic).onChange(of: downloads) {
            updates.controller.updater.automaticallyDownloadsUpdates = downloads
          }
        Button(L("Check for Appdeck updates…")) { updates.check() }
      }
      Text(L("Appdeck verifies the signature of each update from its GitHub release channel."))
        .font(.callout).foregroundStyle(.secondary)
    }.formStyle(.grouped)
  }
}
