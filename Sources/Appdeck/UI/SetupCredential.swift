import AppdeckKit
import SwiftUI

enum KeyMethod: String, CaseIterable {
  case device = "Connected device"
  case manual = "Paste key"
  case backup = "Backup"
}

struct SetupCredential: View {
  @Bindable var model: Model
  @Binding var method: KeyMethod
  @Binding var keyText: String
  let submit: () -> Void
  @FocusState private var answerFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Label(L("Account key"), systemImage: "key").font(.title.bold())
      Picker(L("Key setup"), selection: $method) {
        ForEach(KeyMethod.allCases, id: \.self) { Text(L($0.rawValue)).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
      switch method {
      case .device:
        deviceSetup
      case .manual:
        SecureField(L("Existing account key"), text: $keyText).font(
          .system(size: 16, design: .monospaced)
        )
        .textFieldStyle(.roundedBorder).controlSize(.large).onSubmit(submit)
        Text(
          L(
            "Paste your existing ipadecrypt key as 32 hexadecimal characters or Base64. It is saved locally for this account. Its first use confirms whether it works."
          )
        )
        .foregroundStyle(.secondary)
      case .backup:
        Text(
          L(
            "Choose a backup folder that contains config.json and credentials for your signed-in account."
          )
        )
        .foregroundStyle(.secondary)
      }
      if let message = model.accountMessage {
        Text(message).font(.callout).foregroundStyle(.secondary)
      }
    }
    .onChange(of: method) {
      keyText = ""
      model.accountMessage = nil
    }
    .onChange(of: model.signEvent) { _, event in
      if case .device(let prompt) = event {
        answerFocused = prompt != .identifier
      } else {
        answerFocused = false
      }
    }
    .onChange(of: model.connectionRequest) { _, request in answerFocused = request != nil }
  }

  private var deviceSetup: some View {
    VStack(alignment: .leading, spacing: 16) {
      if model.setup == .ready {
        Label(L("Account key available"), systemImage: "checkmark.circle.fill")
          .foregroundStyle(.tint)
      } else {
        Label(
          model.deviceName.map { $0 + " · USB" } ?? L("iPhone or iPad"),
          systemImage: model.deviceName == nil ? "ipad.and.iphone" : "cable.connector"
        )
        .font(.headline)
        if model.deviceName == nil {
          Text(
            L(
              "Your device needs a jailbreak, an SSH service, and an installed App Store app from this Apple Account. Appdeck opens the USB SSH tunnel and creates your key automatically."
            )
          )
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if model.devices.count > 1 {
          ForEach(model.devices) { device in
            Button {
              model.chooseDevice(device)
            } label: {
              Label(device.name, systemImage: "cable.connector")
                .frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.bordered)
          }
        }
        if let request = model.connectionRequest {
          connectionForm(request)
        } else if case .device(let prompt) = model.signEvent, prompt != .identifier {
          VStack(alignment: .leading, spacing: 8) {
            Text(promptTitle(prompt)).font(.headline)
            if prompt == .user || prompt == .keyPath {
              TextField(promptTitle(prompt), text: $keyText)
                .textContentType(prompt == .user ? .username : nil)
                .focused($answerFocused)
            } else {
              SecureField(promptTitle(prompt), text: $keyText).focused($answerFocused)
            }
            Text(promptHelp(prompt)).font(.callout).foregroundStyle(.secondary)
          }.textFieldStyle(.roundedBorder).controlSize(.large).onSubmit(submit)
        }
        if case .failed(let reason) = model.signEvent {
          Label(reason, systemImage: "exclamationmark.circle").font(.callout)
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if let progress = model.deviceProgress {
          HStack(spacing: 12) {
            if model.devices.count > 1 {
              Image(systemName: "cable.connector")
            } else {
              ProgressView().controlSize(.small)
            }
            Text(progress).font(.callout).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        } else if model.signEvent == .working || model.signEvent == .minting {
          HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text(L("Waiting for ipadecrypt…")).font(.callout).foregroundStyle(.secondary)
          }
        }
      }
      Text(L("Once the key is saved, future downloads work without the device."))
        .font(.callout).foregroundStyle(.secondary)
    }
  }

  private func connectionForm(_ request: DeviceConnection.Request) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      if request == .bootstrapLogin {
        Text(L("Bootstrap SSH login")).font(.headline)
        TextField(L("Bootstrap SSH user"), text: $model.bootstrapUser).textContentType(.username)
        SecureField(L("Bootstrap SSH password"), text: $keyText).focused($answerFocused)
        Text(L("Use the login for the device’s bootstrap SSH service. Appdeck reads the OpenSSH ports without changing the device’s settings."))
          .font(.callout).foregroundStyle(.secondary)
        Button(L("Enter SSH Port…")) { model.specifyDevicePort() }.buttonStyle(.link)
      } else {
        Text(L("Device SSH port")).font(.headline)
        TextField(L("Device SSH port"), text: $keyText).focused($answerFocused)
        Text(L("Enter the port of your device’s SSH service with SFTP support. Appdeck checks the connection and opens the USB tunnel automatically."))
          .font(.callout).foregroundStyle(.secondary)
      }
      if let message = model.connectionMessage {
        Label(message, systemImage: "exclamationmark.circle").font(.callout)
          .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }.textFieldStyle(.roundedBorder).controlSize(.large).onSubmit(submit)
  }

  private func promptTitle(_ prompt: StoreSignIn.DevicePrompt) -> String {
    switch prompt {
    case .identifier: L("iPhone or iPad")
    case .user: L("Device SSH user")
    case .password: L("Device SSH password")
    case .keyPath: L("SSH private key path")
    case .keyPassphrase: L("SSH key passphrase")
    case .sudoPassword: L("Device sudo password")
    }
  }

  private func promptHelp(_ prompt: StoreSignIn.DevicePrompt) -> String {
    switch prompt {
    case .user:
      if model.deviceSSHService?.isBootstrapSSH == true {
        L(
          "The device’s bootstrap SSH service was detected on port 44. It usually uses root, even on a rootless jailbreak. Its SSH password can differ from your mobile/sudo password."
        )
      } else if let service = model.deviceSSHService, service.devicePort != 22 {
        String(
          format: L(
            "OpenSSH was detected on device port %d. Use your jailbreak’s SSH user and password, usually mobile on a rootless device."
          ), service.devicePort)
      } else {
        L(
          "Usually mobile on a rootless jailbreak. Use root if your device is configured for a root login."
        )
      }
    case .password: L("Enter the SSH password for your device, not your Apple Account password.")
    case .keyPath: L("Choose the private key used for SSH access to this device.")
    case .keyPassphrase, .sudoPassword: L("Leave empty if no password is needed.")
    case .identifier: ""
    }
  }
}
