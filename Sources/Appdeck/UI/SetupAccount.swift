import AppdeckKit
import SwiftUI

struct ProfileToken: View {
  let identity: AccountIdentity?
  let size: CGFloat
  var body: some View {
    ZStack {
      if let data = identity?.portrait, let portrait = NSImage(data: data) {
        Image(nsImage: portrait).resizable().scaledToFill()
      } else {
        Circle().fill(
          LinearGradient(
            colors: [.indigo.opacity(0.9), .blue.opacity(0.72)], startPoint: .topLeading,
            endPoint: .bottomTrailing))
        if let name = identity?.displayName, !name.isEmpty {
          Text(
            name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
              .uppercased()
          )
          .font(.system(size: size * 0.37, weight: .semibold)).foregroundStyle(.white)
        } else {
          Image(systemName: "person.fill").font(.system(size: size * 0.47, weight: .medium))
            .foregroundStyle(.white)
        }
      }
    }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
  }
}

struct SetupAccount: View {
  @Bindable var model: Model
  @Binding var fields: SignInFields
  let compact: Bool
  let submit: () -> Void
  private enum Field { case email, password, code }
  @FocusState private var focus: Field?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: compact ? 12 : 20) {
      if let profile = model.profile, model.signEvent == nil {
        VStack(spacing: 8) {
          accountEmblem(connected: true)
          Text(model.accountDisplayName)
            .font(.system(size: 30, weight: .bold)).lineLimit(2)
          if !profile.email.isEmpty {
            Text(profile.email).font(.title3).textSelection(.enabled).lineLimit(2)
          }
          Label(L("Signed in with ipadecrypt"), systemImage: "checkmark.circle.fill")
            .font(.callout.weight(.medium)).foregroundStyle(.secondary)
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
        Divider()
        HStack(spacing: 12) {
          Text(
            L(
              "With Contacts access, Appdeck uses the photo from My Card if its email matches this account."
            )
          )
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Spacer()
          Button(L("Sign In Again")) {
            fields = SignInFields()
            fields.email = profile.email
            model.beginSignIn()
          }.buttonStyle(.link)
        }
        if let message = model.accountMessage {
          Text(message).font(.callout).foregroundStyle(.secondary)
        }
      } else {
        let heading =
          compact
          ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 8))
        heading {
          accountEmblem(connected: false)
          Text(L("Sign in to your account"))
            .font(.system(size: compact ? 24 : 30, weight: .bold))
            .multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, alignment: compact ? .leading : .center)
        VStack(spacing: 0) {
          field("Apple Account email", symbol: "at") {
            if fields.showsPassword {
              Text(fields.email).foregroundStyle(.primary).textSelection(.enabled)
            } else {
              TextField(L("Email address"), text: $fields.email).textContentType(.username)
                .focused($focus, equals: .email).disabled(model.signEvent != .email)
            }
          }
          if fields.showsPassword {
            Divider().padding(.leading, 48)
            field("Password", symbol: "key") {
              if fields.sentPassword {
                Label(L("Password submitted"), systemImage: "checkmark").font(.body)
                  .foregroundStyle(.secondary)
              } else {
                SecureField(L("Password"), text: $fields.password).textContentType(.password)
                  .focused($focus, equals: .password).disabled(model.signEvent != .password)
              }
            }.transition(.opacity.combined(with: .move(edge: .top)))
          }
          if fields.showsCode {
            Divider().padding(.leading, 48)
            field("Verification code", symbol: "number") {
              TextField(L("6-digit code"), text: $fields.code).textContentType(.oneTimeCode)
                .monospacedDigit().focused($focus, equals: .code).disabled(model.signEvent != .code)
            }.transition(.opacity.combined(with: .move(edge: .top)))
          }
        }.textFieldStyle(.plain)
          .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
          .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.14)) }
          .clipped().onSubmit(submit)
          .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: fields.showsPassword)
          .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: fields.showsCode)
        if case .failed(let reason) = model.signEvent {
          Label(reason, systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(
            .secondary)
        } else if model.signEvent == .working {
          HStack {
            ProgressView().controlSize(.small)
            Text(L("Waiting for ipadecrypt…")).font(.callout).foregroundStyle(.secondary)
          }
        }
      }
      Label {
        Text(
          L(
            "ipadecrypt needs this sign-in to access your App Store account. Appdeck never sends your sign-in details to its developer."
          )
        )
        .font(.callout).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "lock.shield").foregroundStyle(.tint)
      }
      .foregroundStyle(.secondary)
    }
    .task(id: model.profile) {
      if model.profile != nil && model.signEvent == nil {
        model.refreshPersonalCard(requestAccess: true)
      }
    }
    .onChange(of: model.signEvent, initial: true) { _, event in
      fields.receive(event)
      switch event {
      case .email: focus = .email
      case .password: focus = .password
      case .code: focus = .code
      default: focus = nil
      }
    }
  }

  private func accountEmblem(connected: Bool) -> some View {
    ProfileToken(identity: connected ? model.identity : nil, size: compact ? 48 : 80)
      .padding(compact ? 4 : 8)
      .background(.indigo.opacity(0.08), in: Circle())
      .overlay { Circle().strokeBorder(.indigo.opacity(0.15)) }
      .overlay(alignment: .bottomTrailing) {
        Image(nsImage: NSApp.applicationIconImage).resizable()
          .frame(width: compact ? 24 : 40, height: compact ? 24 : 40)
          .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
      }.accessibilityHidden(true)
  }

  private func field<Content: View>(
    _ title: String, symbol: String, @ViewBuilder content: () -> Content
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: symbol).frame(width: 20).foregroundStyle(.secondary).accessibilityHidden(
        true)
      VStack(alignment: .leading, spacing: 4) {
        Text(L(title)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
        content().font(.system(size: 18)).frame(maxWidth: .infinity, alignment: .leading)
      }
    }.padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 64)
  }
}
