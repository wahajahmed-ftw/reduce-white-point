import Testing
@testable import WhitePointCore

@Suite struct CommandTests {
    @Test func noArgumentsShowsStatus() throws {
        #expect(try Command.parse([]) == .status)
    }

    @Test(arguments: [("80", 0.8), ("80%", 0.8), ("25", 0.25), ("100", 1.0), ("62.5", 0.625)])
    func setTakesPercentages(text: String, fraction: Double) throws {
        #expect(try Command.parse(["set", text]) == .set(fraction))
    }

    @Test(arguments: ["24.9", "101", "0", "-50", "abc", "nan", "inf", ""])
    func setRejectsValuesTheSliderCannotReach(text: String) {
        #expect(throws: Command.ParseError.self) { try Command.parse(["set", text]) }
    }

    @Test func setNeedsExactlyOneValue() {
        #expect(throws: Command.ParseError.self) { try Command.parse(["set"]) }
        #expect(throws: Command.ParseError.self) { try Command.parse(["set", "50", "60"]) }
    }

    @Test func unknownCommandsAndStrayArgumentsFail() {
        #expect(throws: Command.ParseError.self) { try Command.parse(["dim"]) }
        #expect(throws: Command.ParseError.self) { try Command.parse(["on", "now"]) }
    }
}
