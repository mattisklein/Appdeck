import AppdeckKit
import SwiftUI

struct SetupAssistant: View {
  @Bindable var model: Model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var fields = SignInFields()
  @State private var keyMethod = KeyMethod.device
  @State private var keyText = ""
  @State private var confirmReplacement = false

  private var title: String {
    switch model.wizard {
    case .welcome: L("Welcome to Appdeck")
    case .tool: L(model.localVersion == nil ? "Set up IPA decryption" : "Download and decrypt IPAs")
    case .account: L("Your Apple Account")
    case .credential: L("Set up your account key")
    case .finish: L("Ready for downloads")
    }
  }

  @State private var backward = false
  var body: some View {
    GeometryReader { geo in
      let compact = geo.size.width < 840
      let inset = min(72, max(24, (geo.size.width * 0.044 / 4).rounded() * 4))
      let usable = geo.size.width - 2 * inset
      let introductionWidth = (usable * 0.38 / 4).rounded(.down) * 4
      VStack(spacing: 0) {
        ScrollView {
          let stacked = compact && (model.wizard == .account || model.wizard == .credential)
          let layout =
            stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: compact ? 24 : 48))
          layout {
            introduction(compact: compact, width: geo.size.width, stacked: stacked)
              .frame(width: stacked ? usable : introductionWidth, alignment: .leading)
            stepWorkspace(compact: compact)
              .frame(
                maxWidth: model.wizard == .welcome
                  ? max(260, (geo.size.height - 248) * 4 / 3) : .infinity
              )
              .frame(maxWidth: .infinity, alignment: .center)
          }
          .id(model.wizard).transition(pageTransition)
          .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: model.wizard)
          .padding(.horizontal, inset).padding(.vertical, 16)
          .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - 120))
        }.scrollBounceBehavior(.basedOnSize)
          .padding(.top, 44)
        navigationFooter
          .padding(.horizontal, inset).frame(height: 76)
      }
      .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
    }
    .task(id: model.wizard) {
      keyText = model.signEvent == .device(.user) ? model.suggestedDeviceUser : ""
      keyMethod = .device
      model.accountMessage = nil
      if model.wizard == .tool { await model.checkRelease() }
      if model.wizard == .account, model.profile == nil, model.signEvent == nil,
        model.localVersion != nil
      {
        model.beginSignIn()
      }
      if model.wizard != .account {
        fields = SignInFields()
        if model.signEvent != nil && !model.deviceSessionActive { model.cancelSignIn() }
      } else if let email = model.profile?.email {
        fields.email = email
      }
    }
    .onChange(of: model.signEvent) { _, event in
      keyText = event == .device(.user) ? model.suggestedDeviceUser : ""
    }
    .onChange(of: model.connectionRequest) { keyText = "" }
    .onChange(of: keyMethod) {
      if keyMethod != .device { model.cancelSignIn() }
    }
    .onDisappear {
      fields = SignInFields()
      keyText = ""
    }
    .alert(L("Replace the saved account key?"), isPresented: $confirmReplacement) {
      Button(L("Cancel"), role: .cancel) { keyText = "" }
      Button(L("Replace key"), role: .destructive) { storeKey(replace: true) }
    } message: {
      Text(L("The current key for this account will be replaced on this Mac."))
    }
  }

  private var pageTransition: AnyTransition {
    if reduceMotion { return .opacity }
    return .asymmetric(
      insertion: .opacity.combined(with: .offset(x: backward ? -32 : 32)),  // grid: ok incoming step movement
      removal: .opacity.combined(with: .offset(x: backward ? 20 : -20)))  // grid: ok outgoing step movement
  }
  private func introduction(compact: Bool, width: CGFloat, stacked: Bool) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      if model.wizard == .welcome {
        Image(nsImage: NSApp.applicationIconImage).resizable()
          .frame(width: compact ? 56 : 76, height: compact ? 56 : 76)
          .accessibilityHidden(true)
      }
      Text(title).font(
        .system(size: stacked ? 30 : compact ? 34 : min(60, width * 0.042), weight: .bold)
      )
      .tracking(compact ? -1.3 : -2)
      .fixedSize(horizontal: false, vertical: true)
      Text(explanation).font(.system(size: compact ? 15 : 18)).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      if !stacked && [.welcome, .account, .credential].contains(model.wizard) {
        VStack(alignment: .leading, spacing: 12) {
          statusRow(
            "Download & decrypt", symbol: "terminal", value: model.localVersion ?? L("Not installed"),
            ready: model.localVersion != nil)
          statusRow(
            "Apple Account", symbol: "person.crop.circle",
            value: model.profile == nil ? L("Sign-in required") : L("Signed in"),
            ready: model.profile != nil)
          statusRow(
            "Account key", symbol: "key",
            value: L(model.setup == .ready ? "Available" : "Required for downloads"),
            ready: model.setup == .ready)
        }.padding(.top, 8)
      }
    }
  }

  private func statusRow(_ title: String, symbol: String, value: String, ready: Bool) -> some View {
    HStack(spacing: 12) {
      Image(systemName: symbol).frame(width: 20).foregroundStyle(.secondary)
      Text(L(title)).font(.callout.weight(.medium))
      Spacer(minLength: 4)
      Text(value).font(.callout).foregroundStyle(.secondary)
      Image(systemName: ready ? "checkmark.circle.fill" : "circle")
        .foregroundStyle(ready ? Color.accentColor : Color.secondary.opacity(0.55))
        .accessibilityHidden(true)
    }
  }

  private var explanation: String {
    switch model.wizard {
    case .welcome:
      L("Bring an IPA or choose an app in the Store. Appdeck saves a decrypted copy on your Mac.")
    case .tool:
      L("Appdeck checks the official macOS release and verifies the download before installing it.")
    case .account:
      L(
        "Use the Apple Account that owns your apps. The session stays on this Mac for future downloads."
      )
    case .credential where model.profile != nil && !model.deviceSessionActive && model.setup != .ready && keyMethod == .device:
      L("Your ipadecrypt Store session is saved. Restarting its device assistant asks for your Apple password again.")
    case .credential:
      L(
        "Connect your iPhone or iPad once. Appdeck detects it over USB and creates the account key for future downloads."
      )
    case .finish:
      L("Open an app’s product page and choose Download IPA. Finished files appear in Downloads.")
    }
  }

  @ViewBuilder private func stepWorkspace(compact: Bool) -> some View {
    if model.wizard == .welcome {
      OnboardingFilm(language: model.language == "system" ? InterfaceLanguage.current : model.language)
    } else {
      VStack(alignment: .leading, spacing: 20) {
        switch model.wizard {
        case .tool:
          Label("ipadecrypt", systemImage: "terminal").font(.title.bold())
          Divider()
          ToolStatusBlock(model: model, setupFooterHandlesInstall: model.localVersion == nil)
        case .account:
          SetupAccount(model: model, fields: $fields, compact: compact, submit: primaryAction)
        case .credential:
          SetupCredential(
            model: model, method: $keyMethod, keyText: $keyText, submit: primaryAction)
        case .finish:
          Label(L("Downloads"), systemImage: "arrow.down.circle").font(.title.bold())
          Divider()
          Label(L("Account connected"), systemImage: "checkmark.circle")
          Label(L("Account key available"), systemImage: "checkmark.circle")
          Text(model.directory.abbreviatedPath).font(.callout.monospaced()).foregroundStyle(.secondary)
          Button(L("Prefer to save elsewhere?"), systemImage: "folder") { model.chooseDownloadFolder() }
            .buttonStyle(.link)
        case .welcome: EmptyView()
        }
      }.padding(compact ? 20 : 28).frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .top) {
          if model.wizard == .account {
            RoundedRectangle(cornerRadius: 20)
              .strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false)
          }
        }
    }
  }
  private var navigationFooter: some View {
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 8) {
        Text(
          String(format: L("Step %d of %d"), model.wizard.rawValue + 1, WizardStep.allCases.count)
        )
        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
        HStack(spacing: 4) {
          ForEach(WizardStep.allCases, id: \.rawValue) { step in
            Capsule().fill(
              step.rawValue <= model.wizard.rawValue ? Color.accentColor : .secondary.opacity(0.25)
            )
            .frame(width: 20, height: 4)
          }
        }.accessibilityHidden(true)
      }
      Spacer()
      if model.wizard != .finish {
        Button(L("Browse First")) { model.closePanel() }
          .buttonStyle(.link).keyboardShortcut(.cancelAction)
      }
      if model.wizard != .welcome && model.wizard != .finish {
        Button(action: back) {
          Image(systemName: "chevron.left").frame(width: 28, height: 28)
        }.buttonStyle(.bordered).buttonBorderShape(.circle).accessibilityLabel(L("Back")).help(
          L("Back"))
      }
      Button(action: primaryAction) {
        Text(primaryTitle).lineLimit(1).frame(width: 144)
      }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .keyboardShortcut(.defaultAction).disabled(primaryDisabled)
    }
  }

  private var primaryTitle: String {
    switch model.wizard {
    case .credential:
      switch keyMethod {
      case .device:
        if model.setup == .ready {
          L("Continue")
        } else if model.connectionRequest != nil {
          L("Connect Device")
        } else if case .failed = model.signEvent {
          L("Try Again")
        } else if model.signEvent == .device(.identifier) {
          L("Waiting for Device")
        } else if case .device = model.signEvent {
          L("Continue")
        } else {
          L(model.deviceSessionActive ? "Connecting…" : "Connect Device")
        }
      case .manual: L("Save key")
      case .backup: L("Choose Backup…")
      }
    case .finish: L("Discover Apps")
    case .tool where model.localVersion == nil:
      L(model.release == nil ? "Check for Updates" : "Install ipadecrypt")
    case .account where model.localVersion == nil: L("Set up tool")
    case .account where model.signEvent == nil && model.profile == nil: L("Sign In to Apple")
    case .account:
      if case .failed = model.signEvent { L("Try Again") } else { L("Continue") }
    default: L("Continue")
    }
  }

  private var primaryDisabled: Bool {
    switch model.wizard {
    case .tool where model.localVersion == nil: model.toolBusy || model.current != nil
    case .account:
      switch model.signEvent {
      case .email, .password, .code: !fields.canSubmit(model.signEvent)
      case .working, .complete: true
      default: false
      }
    case .credential where keyMethod == .manual: keyText.isEmpty
    case .credential where keyMethod == .device && model.setup != .ready:
      if let request = model.connectionRequest {
        switch request {
        case .bootstrapLogin:
          !SSHBootstrap.validUser(model.bootstrapUser.trimmingCharacters(in: .whitespacesAndNewlines))
            || keyText.isEmpty || keyText.contains(where: { $0.isNewline || $0 == "\0" })
        case .port:
          Int(keyText).map { !(1...65535).contains($0) } ?? true
        }
      } else {
        switch model.signEvent {
        case .device(.identifier), .working, .minting: true
        case .device(let prompt):
          !prompt.allowsEmpty
            && (prompt == .user || prompt == .keyPath
              ? keyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : keyText.isEmpty)
        default: false
        }
      }
    default: false
    }
  }

  private func primaryAction() {
    guard !primaryDisabled else { return }
    backward = false
    switch model.wizard {
    case .welcome: model.wizard = .tool
    case .tool:
      if model.localVersion != nil {
        switch model.setup {
        case .accountMissing: model.wizard = .account
        case .credentialMissing: model.wizard = .credential
        case .ready: model.wizard = .finish
        }
      } else if model.release == nil {
        Task { await model.checkRelease() }
      } else {
        Task { await model.install() }
      }
    case .account:
      switch model.signEvent {
      case .email, .password, .code:
        if let value = fields.takeAnswer(for: model.signEvent) { model.submit(value) }
      case .failed: model.beginSignIn()
      case nil:
        if model.localVersion == nil {
          model.wizard = .tool
        } else if model.profile == nil {
          model.beginSignIn()
        } else {
          model.wizard = model.setup == .ready ? .finish : .credential
        }
      default: break
      }
    case .credential:
      if keyMethod == .device {
        if model.setup == .ready {
          model.wizard = .finish
        } else if model.connectionRequest != nil {
          let answer = keyText
          keyText = ""
          model.submitDeviceConnection(answer)
        } else if case .device = model.signEvent {
          let answer = keyText
          keyText = ""
          model.submit(answer)
        } else {
          model.beginDeviceSetup()
        }
      } else if model.profile?.hasCredentialFile() == true {
        confirmReplacement = true
      } else {
        storeKey(replace: false)
      }
    case .finish:
      model.closePanel()
      model.select(.discover)
    }
  }

  private func storeKey(replace: Bool) {
    if keyMethod == .manual {
      if model.savePastedKey(keyText, replace: replace) { keyText = "" }
    } else if keyMethod == .backup {
      Task { await model.importKey(replace: replace) }
    }
  }

  private func back() {
    backward = true
    fields = SignInFields()
    keyText = ""
    model.cancelSignIn()
    if let prior = WizardStep(rawValue: model.wizard.rawValue - 1) { model.wizard = prior }
  }
}
