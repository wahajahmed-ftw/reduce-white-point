import Foundation
import WhitePointCore

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("whitepoint: \(message)\n".utf8))
    exit(1)
}

let command: Command
do {
    command = try Command.parse(Array(CommandLine.arguments.dropFirst()))
} catch {
    fail("\(error)\n\n\(Command.usage)")
}

if command == .help {
    print(Command.usage)
    exit(0)
}
guard WhitePoint.isAvailable else { fail(WhitePoint.Unavailable().description) }

do {
    switch command {
    case .status, .help:
        break
    case .on:
        WhitePoint.isEnabled = true
        try WhitePoint.apply()
    case .off:
        WhitePoint.isEnabled = false
        try WhitePoint.apply()
    case .toggle:
        WhitePoint.isEnabled.toggle()
        try WhitePoint.apply()
    case .set(let intensity):
        WhitePoint.intensity = intensity
        try WhitePoint.apply()
    case .apply:
        try WhitePoint.apply()
    case .reset:
        try WhitePoint.restoreStock()
    }
} catch {
    fail("\(error)")
}

let state = WhitePoint.isEnabled ? "on" : "off"
let percent = Int((WhitePoint.intensity * 100).rounded())
print("Reduce White Point: \(state), intensity \(percent)%")
