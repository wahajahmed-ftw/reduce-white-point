/// The `whitepoint` command line, parsed.
public enum Command: Equatable, Sendable {
    case status
    case on
    case off
    case toggle
    /// Intensity as a fraction, 0.25...1.0.
    case set(Double)
    /// Re-send the current setting to WindowServer (what the menu bar app does after display changes).
    case apply
    /// Put the screen back to stock macOS without changing the setting (for when the app isn't running:
    /// a running app applies the setting again).
    case reset
    case help

    public static let usage = """
        usage: whitepoint [command]

          status        show whether Reduce White Point is on, and its intensity (default)
          on | off      turn it on or off
          toggle        switch it
          set <25-100>  set the intensity in percent, like the iPhone slider (80 is Apple's default)
          apply         send the current setting to the screen again
          reset         put the screen back to normal without changing the setting
                        (if the app is running it re-applies the setting; use 'off' instead)
        """

    public struct ParseError: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    static let simpleCommands: [String: Command] = [
        "status": .status, "on": .on, "off": .off, "toggle": .toggle, "apply": .apply, "reset": .reset,
        "help": .help, "-h": .help, "--help": .help,
    ]

    public static func parse(_ arguments: [String]) throws -> Command {
        guard let name = arguments.first else { return .status }
        let rest = arguments.dropFirst()
        if let command = simpleCommands[name] {
            guard rest.isEmpty else { throw ParseError(description: "'\(name)' takes no arguments") }
            return command
        }
        switch name {
        case "set":
            guard rest.count == 1, let text = rest.first else {
                throw ParseError(description: "'set' needs one percentage, e.g. whitepoint set 80")
            }
            let digits = text.hasSuffix("%") ? String(text.dropLast()) : text
            // Plain decimals only: Double() would also take "0x50", "1e2", "nan" and "inf".
            guard !digits.contains(where: \.isLetter), let percent = Double(digits) else {
                throw ParseError(description: "'\(text)' is not a number")
            }
            let fraction = percent / 100
            guard Formula.intensityRange.contains(fraction) else {
                throw ParseError(description: "intensity must be between 25 and 100 (got \(text))")
            }
            return .set(fraction)
        default:
            throw ParseError(description: "unknown command '\(name)'")
        }
    }
}
