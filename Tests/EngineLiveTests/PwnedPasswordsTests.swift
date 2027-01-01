import Engine
@testable import EngineLive
import Foundation
import Testing

@Suite struct PwnedPasswordsTests {
    @Test func onlyTheFirstFiveCharactersOfTheHashAreTheRange() {
        // The SHA-1 of "password" is 5BAA61E4C9B93F3F0682250B6CF8331B7EE68FD8.
        let hash = PwnedPasswords.hashParts(of: "password")
        #expect(hash.start == "5BAA6")
        #expect(hash.ending == "1E4C9B93F3F0682250B6CF8331B7EE68FD8")
        #expect(PwnedPasswords.hashParts(of: "").start.count == 5)
    }

    @Test func theCountIsReadFromTheLineOfTheEnding() throws {
        let answer = "0018A45C4D1DEF81644B54AB7F969B88D65:1\r\n1E4C9B93F3F0682250B6CF8331B7EE68FD8:52256179\r\n"
            + "011053FD0102E94D6AE2F8B83D76FAF94F6:0\r\n"
        #expect(try PwnedPasswords.count(of: "1E4C9B93F3F0682250B6CF8331B7EE68FD8", in: answer) == 52_256_179)
        // A line the service adds as padding has the count zero.
        #expect(try PwnedPasswords.count(of: "011053FD0102E94D6AE2F8B83D76FAF94F6", in: answer) == 0)
        #expect(try PwnedPasswords.count(of: "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF", in: answer) == 0)
    }

    @Test func invalidRangesNeverReportANegativeCheck() {
        let ending = String(repeating: "A", count: 35)
        for answer in ["", "\r\n", "<html>error</html>", "XYZ:1", "\(ending):", "\(ending):-1", "\(ending):0",
                       "\(ending):+2", "\(ending):abc", "\(ending):1:2", "\(ending):18446744073709551616",
                       "\(ending):1\nbad", "\(ending):0\n\(ending):1", "\(ending):0\n\n\(ending):0"] {
            #expect(throws: EngineError.self) { _ = try PwnedPasswords.count(of: ending, in: answer) }
        }
    }

    @Test func onlyCompleteSuccessfulResponsesAreInterpreted() throws {
        let ending = String(repeating: "B", count: 35)
        let valid = Data("\(ending):2\n".utf8)
        #expect(try PwnedPasswords.count(of: ending, data: valid, status: 200) == 2)
        for code in [204, 206, 302, 429, 500] {
            #expect(throws: EngineError.self) { _ = try PwnedPasswords.count(of: ending, data: valid, status: code) }
        }
        #expect(throws: EngineError.self) {
            _ = try PwnedPasswords.count(of: ending, data: Data([0xff]), status: 200)
        }
    }

    /// Asks the real service. Off unless PASSVAULT_TEST_PWNED=1: the tests use the local server only.
    /// The two passwords are synthetic: a well-known one and a random one.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PASSVAULT_TEST_PWNED"] == "1"))
    func theRealServiceKnowsAWellKnownPasswordAndNotARandomOne() async throws {
        #expect(try await PwnedPasswords().timesLeaked("password") > 1_000)
        #expect(try await PwnedPasswords().timesLeaked("synthetic-" + UUID().uuidString + UUID().uuidString) == 0)
    }
}
