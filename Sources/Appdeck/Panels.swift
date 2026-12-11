import AppKit
import AppdeckKit
import SwiftUI

struct AccountPanel: View {
  @Bindable var model: Model
  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      PanelHeading(title: L("Account"), icon: "person.crop.circle", done: model.closePanel)
      if let profile = model.profile {
        HStack(spacing: 16) {
          ProfileToken(identity: model.identity, size: 60)
          VStack(alignment: .leading, spacing: 4) {
            Text(model.accountDisplayName).font(.title2.bold())
            if !profile.email.isEmpty { Text(profile.email).textSelection(.enabled) }
            Text(L(model.setup == .ready ? "Ready for downloads" : "Credential required")).foregroundStyle(.secondary)
          }
        }
        Button(L("Sign In Again")) {
          model.showWizard(.account)
          model.beginSignIn()
        }
        .task(id: profile) { model.refreshPersonalCard(requestAccess: true) }
        if model.setup != .ready {
          Button(L("Continue Setup")) { model.showWizard(.credential) }.buttonStyle(.borderedProminent)
        }
      } else {
        Text(
          L(
            "Connect the Apple Account that owns the apps you want to download."
          )
        ).foregroundStyle(.secondary)
        Button(L("Set Up Account")) {
          model.showWizard(model.localVersion == nil ? .tool : .account)
        }.buttonStyle(.borderedProminent)
      }
      if let message = model.accountMessage {
        Text(message).font(.callout).foregroundStyle(.secondary)
      }
    }.padding(28).frame(width: 480).noInitialFocus()
  }
}
struct PanelHeading: View {
  let title: String, icon: String
  let done: () -> Void
  var body: some View {
    HStack {
      Label(title, systemImage: icon).font(.title2.bold())
      Spacer()
      Button(L("Done"), action: done).keyboardShortcut(.cancelAction)
    }
  }
}
struct ToolStatusBlock: View {
  @Bindable var model: Model
  var setupFooterHandlesInstall = false
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
        GridRow {
          Text(L("Installed")).foregroundStyle(.secondary)
          Text(model.localVersion ?? L("Not installed")).fontWeight(.semibold)
        }
        GridRow {
          Text(L("Latest release")).foregroundStyle(.secondary)
          Text(model.release?.tag_name ?? L(model.toolBusy ? "Checking…" : "Unknown"))
        }
      }
      Text(Tool.installed.path).font(.callout.monospaced()).foregroundStyle(.secondary)
        .textSelection(.enabled)
      HStack {
        if !setupFooterHandlesInstall {
          Button(L("Check for Updates")) { Task { await model.checkRelease() } }.disabled(
            model.toolBusy)
        }
        if model.toolBusy {
          ProgressView().controlSize(.small)
        } else if model.hasUpdate && !setupFooterHandlesInstall {
          Button(L(model.localVersion == nil ? "Install ipadecrypt" : "Install Update")) {
            Task { await model.install() }
          }.buttonStyle(.borderedProminent).disabled(model.current != nil)
        } else if !model.hasUpdate && model.release != nil && model.toolError == nil {
          Label(L("Up to date"), systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(
            .callout)
        }
      }
      if let error = model.toolError {
        Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
      }
    }
  }
}
struct PreferencesPanel: View {
  @Bindable var model: Model
  @Environment(\.openWindow) private var openWindow
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    TabView {
      Tab(L("Store"), systemImage: "storefront") {
        VStack(alignment: .leading, spacing: 16) {
          HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
              Text("Appdeck").font(.title.bold())
              if let version = Bundle.main.object(
                forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              {
                Text(L("Version") + " " + version).font(.callout).foregroundStyle(.secondary)
              }
            }
          }.padding(.horizontal, 4)
          Form {
            Section {
              Picker(L("Language"), selection: $model.language) {
                Text(L("System")).tag("system")
                Text("Deutsch").tag("de")
                Text("English").tag("en")
              }
              Picker(L("Storefront"), selection: $model.country) {
                ForEach(["de", "at", "ch", "us", "gb", "ca", "fr", "nl", "au"], id: \.self) { iso in
                  Text(
                    Locale(identifier: InterfaceLanguage.current).localizedString(
                      forRegionCode: iso.uppercased()) ?? iso.uppercased()
                  ).tag(iso)
                }
              }
            }
            Section(L("Download folder")) {
              LabeledContent {
                Button(L("Choose folder…")) { model.chooseDownloadFolder() }
              } label: {
                Text(model.directory.abbreviatedPath).lineLimit(2).truncationMode(.middle).help(model.directory.path)
              }
            }
          }.formStyle(.grouped).scrollContentBackground(.hidden)
          Button(L("Open Setup Assistant"), systemImage: "wand.and.stars") {
            dismiss()
            openWindow(id: "store")
            model.showWizard(.welcome)
          }.controlSize(.large)
        }.padding(24)
      }
      Tab(L("Download & decrypt"), systemImage: "arrow.down.app") {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            Label("ipadecrypt", systemImage: "terminal").font(.title.bold())
            ToolStatusBlock(model: model)
              .frame(maxWidth: .infinity, alignment: .leading).padding(20).background(
                .background.secondary, in: RoundedRectangle(cornerRadius: 16))
          }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }.task { await model.checkRelease() }
      }
      Tab(L("App updates"), systemImage: "arrow.triangle.2.circlepath") {
        AppUpdatePreferences()
      }
    }.frame(width: 552, height: 424).noInitialFocus()
  }
}
