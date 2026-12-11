import Foundation
import Testing
@testable import Ghostty

struct ProgramStatusTests {
    private func den(_ status: String) throws -> Den.Status {
        try JSONDecoder().decode(Den.Status.self, from: Data(status.utf8))
    }

    @Test func aDensDotIsItsMostUrgentProgramRecord() throws {
        #expect(try den(#"{"phase":"Running"}"#).program == nil)
        #expect(try den(#"{"programStatus":[]}"#).program == nil)
        #expect(try den(#"{"programStatus":[{"state":"working","msg":"x"}]}"#).program == "busy")
        #expect(try den(#"{"programStatus":[{"state":"done"},{"id":"a","state":"blocked","kind":"permission"}]}"#).program == "waiting")
        #expect(try den(#"{"programStatus":[{"state":"idle"},{"id":"a","state":"done"}]}"#).program == "done")
        // A busy record is still there under a more urgent done one: the Space is at work.
        #expect(try den(#"{"programStatus":[{"state":"working"},{"id":"a","state":"done"}]}"#).programs == ["busy", "done"])
        // Messages and progress don't change the Den, so views don't redraw for them.
        #expect(try den(#"{"programStatus":[{"state":"working","progress":1}]}"#)
                == den(#"{"programStatus":[{"state":"working","progress":2}]}"#))
    }

    @Test func urgentOrdersWaitingErrorDoneBusyIdle() {
        #expect(Den.urgent([]) == nil)
        #expect(Den.urgent(["idle", "busy"]) == "busy")
        #expect(Den.urgent(["busy", "done"]) == "done")
        #expect(Den.urgent(["done", "error"]) == "error")
        #expect(Den.urgent(["error", "waiting", "idle"]) == "waiting")
    }
}
