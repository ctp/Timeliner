//
//  ReadOnlyInterfaceTests.swift
//  TimelinerTests
//
//  The app only displays timelines; editing belongs to the `timeliner` tool.
//  This looks for ways to edit in a real window of the test host app. Dragging
//  events isn't covered: simulated drags don't reach a background window.
//

import AppKit
import SwiftData
import Testing
@testable import Timeliner

extension LiveDocumentTests {
    private func views<V: NSView>(_ type: V.Type, in view: NSView) -> [V] {
        (view as? V).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
    }

    private func rowActions(_ table: NSTableView, _ row: Int) -> [NSTableViewRowAction] {
        [.leading, .trailing].flatMap { table.delegate?.tableView?(table, rowActionsForRow: row, edge: $0) ?? [] }
    }

    private func canDrag(_ table: NSTableView, _ row: Int) -> Bool {
        if let outline = table as? NSOutlineView, let item = outline.item(atRow: row) {
            return outline.dataSource?.outlineView?(outline, pasteboardWriterForItem: item) != nil
        }
        return table.dataSource?.tableView?(table, pasteboardWriterForRow: row) != nil
    }

    @Test func interfaceCannotEdit() async throws {
        let url = try makeDocument()
        let (document, _) = try await open(url)
        defer { document.close() }
        var laneA = Timeliner.Operation(.add, .lane), laneB = laneA
        (laneA.name, laneB.name) = ("A", "B")
        var span = Timeliner.Operation(.add, .event)
        (span.title, span.start, span.end, span.lane) = ("Span", "2026-03-01", "2026-03-20", "A")
        var point = Timeliner.Operation(.add, .event)
        (point.title, point.start, point.lane) = ("Point", "2026-03-10", "B")
        var era = Timeliner.Operation(.add, .era)
        (era.name, era.start, era.end) = ("Era", "2026-03-02", "2026-03-18")
        #expect(await send(.apply, url, [laneA, laneB, span, point, era]).failure == nil)
        let before = try #require(await send(.contents, url).contents)
        try await Task.sleep(for: .seconds(1)) // The timeline zooms to fit.

        let window = try #require(document.windowControllers.first?.window)
        window.setContentSize(CGSize(width: 1100, height: 500))
        let content = try #require(window.contentView)
        let sidebar = try #require(views(NSTableView.self, in: content).first)

        // Select each row, which shows it in the inspector, and check it can't be deleted or moved.
        for row in 0..<sidebar.numberOfRows {
            window.makeFirstResponder(sidebar)
            sidebar.selectRowIndexes([row], byExtendingSelection: false)
            try await Task.sleep(for: .milliseconds(400))
            #expect(!views(NSTextField.self, in: content).contains { $0.isEditable }, "Editable text, row \(row)")
            #expect(views(NSColorWell.self, in: content).isEmpty, "Color well, row \(row)")
            #expect(rowActions(sidebar, row).isEmpty, "Swipe to delete, row \(row)")
            #expect(!canDrag(sidebar, row), "Can be reordered, row \(row)")
        }

        let after = try #require(await send(.contents, url).contents)
        #expect(after.lanes == before.lanes)
        #expect(after.events == before.events)
        #expect(after.eras == before.eras)
        let toolbar = window.toolbar?.items.map(\.label) ?? []
        #expect(!toolbar.contains("Add Sample"), "\(toolbar)")

        // The tool can delete an item while the inspector shows it.
        sidebar.selectRowIndexes([1], byExtendingSelection: false)
        try await Task.sleep(for: .milliseconds(400))
        // Optional picture of the window, for checking its layout by eye.
        if let file = ProcessInfo.processInfo.environment["WINDOW_IMAGE"] {
            try image(document).write(to: URL(filePath: file))
        }
        var delete = Timeliner.Operation(.delete, .lane)
        delete.target = "A"
        #expect(await send(.apply, url, [delete]).failure == nil)
        try await Task.sleep(for: .milliseconds(400))
        #expect(sidebar.numberOfRows == before.lanes.count + before.eras.count + 1)
    }
}
