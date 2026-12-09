import Foundation
import Testing
@testable import Ghostty

struct InfoValueTests {
    @Test func roundTripsByType() throws {
        #expect(InfoValue.format(nil, type: "string") == "")
        #expect(InfoValue.format("hi", type: "string") == "hi")
        #expect(InfoValue.format(NSNumber(value: 30), type: "integer") == "30")
        #expect(InfoValue.format(["a", "b"], type: "array", items: "string") == "a, b")
        #expect(InfoValue.format([["text": "x"]], type: "array", items: nil) == #"[{"text":"x"}]"#)

        #expect(try InfoValue.parse("  ", type: "string") is NSNull)
        #expect(try InfoValue.parse(" hi", type: "string") as? String == " hi")
        #expect(try InfoValue.parse("42", type: "integer") as? Int == 42)
        #expect(throws: InfoValue.Invalid.self) { try InfoValue.parse("4x", type: "integer") }
        #expect(try InfoValue.parse("a, ,b", type: "array", items: "string") as? [String] == ["a", "b"])
        #expect(try InfoValue.parse(#"[{"text":"x"}]"#, type: "array") as? [[String: String]] == [["text": "x"]])
        #expect(throws: InfoValue.Invalid.self) { try InfoValue.parse("{", type: nil) }
    }
}
