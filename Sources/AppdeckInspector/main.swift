import AppdeckKit
import Darwin
import Foundation

guard CommandLine.arguments.count == 3 else { exit(64) }
var cpu = rlimit(rlim_cur: 20, rlim_max: 20)
var output = rlimit(rlim_cur: 1_048_576, rlim_max: 1_048_576)
guard setrlimit(RLIMIT_CPU, &cpu) == 0, setrlimit(RLIMIT_FSIZE, &output) == 0 else { exit(70) }
alarm(45)
do {
  let details = try IPAInspector.readForHelper(URL(filePath: CommandLine.arguments[1]))
  try JSONEncoder().encode(details).write(
    to: URL(filePath: CommandLine.arguments[2]), options: .withoutOverwriting)
} catch { exit(65) }
