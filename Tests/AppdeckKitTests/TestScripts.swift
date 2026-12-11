import Foundation

enum TestScripts {
  static func data(_ source: String) -> Data {
    // /usr/bin/python3 is an Xcode tool-resolution shim. Parallel launches on a
    // fresh CI host can spend the simulated listener's entire deadline in it.
    let interpreter = ProcessInfo.processInfo.environment["APPDECK_TEST_PYTHON"] ?? "/usr/bin/python3"
    return Data(source.replacingOccurrences(of: "#!/usr/bin/python3", with: "#!" + interpreter).utf8)
  }
}
