//
//  DocumentSnapshotTests.swift
//  TimelinerTests
//

import Foundation
import Testing
@testable import Timeliner

@MainActor
struct DocumentSnapshotTests {
    private func operations(_ json: String) throws -> [Timeliner.Operation] {
        try JSONDecoder().decode([Timeliner.Operation].self, from: Data(json.utf8))
    }

    @Test func laterOperationsSeeEarlierOnes() throws {
        var snapshot = DocumentSnapshot()
        let items = try snapshot.apply(operations("""
            [{"op":"add","type":"lane","name":"A"},
             {"op":"add","type":"event","title":"E","start":"2026-02","lane":"A"}]
            """))
        #expect(items[1].laneID == items[0].id)
        #expect(snapshot.touched == Set(items.map(\.id)))
    }

    @Test func nullClearsButMissingDoesNot() throws {
        var snapshot = DocumentSnapshot()
        _ = try snapshot.apply(operations(
            #"[{"op":"add","type":"event","title":"E","start":"2026","end":"2027","description":"d"}]"#))
        let item = try snapshot.apply(operations(
            #"[{"op":"set","type":"event","target":"E","end":null}]"#))[0]
        #expect(item.end == nil)
        #expect(item.description == "d")
    }

    @Test func newLanesGoLast() throws {
        var snapshot = DocumentSnapshot()
        let items = try snapshot.apply(operations(
            #"[{"op":"add","type":"lane","name":"A","order":7},{"op":"add","type":"lane","name":"B"}]"#))
        #expect(items[1].order == 8)
    }

    @Test func negativeEraOrderIsRejected() throws {
        var snapshot = DocumentSnapshot()
        let edit = try operations(#"[{"op":"add","type":"era","name":"E","start":"2020","end":"2021","order":-1}]"#)
        #expect(throws: AutomationError.self) { try snapshot.apply(edit) }
    }

    @Test func fieldsMustSuitTheItem() throws {
        var snapshot = DocumentSnapshot()
        let edit = try operations(#"[{"op":"add","type":"lane","name":"A","start":"2020"}]"#)
        #expect(throws: AutomationError.self) { try snapshot.apply(edit) }
    }

    @Test(arguments: ["2024-02-29", "1776", "2026-02", "2026-12-31T23:59"])
    func validDates(_ text: String) throws {
        #expect(try DocumentSnapshot.parseDate(text).isoString == text)
    }

    @Test(arguments: ["2025-02-29", "2026-13", "2026-04-31", "-44", "0", "", "2026-", "2026-01-01T24:00", "2026-01T10:00", "soon"])
    func invalidDates(_ text: String) {
        #expect(throws: AutomationError.self) { try DocumentSnapshot.parseDate(text) }
    }
}
