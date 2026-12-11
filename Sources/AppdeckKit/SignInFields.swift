import Foundation

/// The email stays on screen as later prompts arrive. Secrets live only until submission.
public struct SignInFields {
  public init() {}
  public var email = ""
  public var password = ""
  public var code = ""
  public private(set) var showsPassword = false
  public private(set) var showsCode = false
  public private(set) var sentPassword = false

  public mutating func receive(_ event: StoreSignIn.Event?) {
    switch event {
    case .email:
      showsPassword = false
      showsCode = false
      sentPassword = false
      password = ""
      code = ""
    case .password:
      showsPassword = true
      showsCode = false
      sentPassword = false
      password = ""
      code = ""
    case .code:
      showsPassword = true
      showsCode = true
      sentPassword = true
      password = ""
      code = ""
    case .failed, .complete, .device, .minting, .ready, nil:
      password = ""
      code = ""
    case .working: break
    }
  }

  public func canSubmit(_ event: StoreSignIn.Event?) -> Bool {
    switch event {
    case .email: !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    case .password: !password.isEmpty
    case .code: code.count == 6 && code.utf8.allSatisfy { (48...57).contains($0) }
    default: false
    }
  }

  public mutating func takeAnswer(for event: StoreSignIn.Event?) -> String? {
    guard canSubmit(event) else { return nil }
    switch event {
    case .email:
      email = email.trimmingCharacters(in: .whitespacesAndNewlines)
      return email
    case .password:
      let answer = password
      password = ""
      sentPassword = true
      return answer
    case .code:
      let answer = code
      code = ""
      return answer
    default: return nil
    }
  }
}
