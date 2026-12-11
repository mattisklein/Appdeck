import Foundation

public enum InterfaceLanguage {
  public static var current: String {
    let selection = UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "system"
    if ["de", "en"].contains(selection) { return selection }
    return Locale.preferredLanguages.first?.hasPrefix("de") == true ? "de" : "en"
  }
}

public func L(_ key: String) -> String {
  guard let path = Bundle.main.path(forResource: InterfaceLanguage.current, ofType: "lproj"),
    let bundle = Bundle(path: path)
  else { return key }
  return bundle.localizedString(forKey: key, value: key, table: nil)
}
