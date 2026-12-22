//
//  LiveDocumentTests.swift
//  TimelinerTests
//
//  Opens real documents in the test host app.
//

import AppKit
import Foundation
import SwiftData
import Testing
@testable import Timeliner

@MainActor
@Suite(.serialized)
struct LiveDocumentTests {
    /// Left for the system to clean up, since a closing document releases its database late.
    private func makeDocument() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).timeliner")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        let container = try ModelContainer(for: Schema(TimelinerSchema.models),
                                           configurations: ModelConfiguration(url: url.appending(path: "StoreContent")))
        try ModelContext(container).save()
        return url
    }

    private func wait(_ seconds: Double = 5, until condition: () -> Bool) async throws -> Bool {
        let deadline = Date(timeIntervalSinceNow: seconds)
        while !condition() {
            if Date() > deadline { return false }
            try await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    private func open(_ url: URL) async throws -> (NSDocument, DocumentRegistry.Entry) {
        let (document, _) = try await NSDocumentController.shared.openDocument(withContentsOf: url, display: true)
        #expect(try await wait { DocumentRegistry.shared.entry(for: document) != nil })
        return (document, try #require(DocumentRegistry.shared.entry(for: document)))
    }

    private func send(_ command: AutomationRequest.Command, _ url: URL,
                      _ operations: [Timeliner.Operation] = []) async -> AutomationResponse {
        var request = AutomationRequest(command, document: url.path)
        request.operations = operations
        return await CommandHandler.handle(request)
    }

    private func image(_ document: NSDocument) throws -> Data {
        let view = try #require(document.windowControllers.first?.window?.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return try #require(bitmap.tiffRepresentation)
    }

    private var batch: [Timeliner.Operation] {
        var lane = Timeliner.Operation(.add, .lane)
        lane.name = "Lane"
        var event = Timeliner.Operation(.add, .event)
        (event.title, event.start, event.lane) = ("Event", FlexibleDate(from: Date(), precision: .day).isoString, "Lane")
        return [lane, event]
    }

    @Test func batchRedrawsAndIsOneUndoStep() async throws {
        let url = try makeDocument()
        let (document, _) = try await open(url)
        defer { document.close() }
        try await Task.sleep(for: .milliseconds(500))
        let before = try image(document)

        let response = await send(.apply, url, batch)
        #expect(response.failure == nil)
        #expect(response.documents?.first?.modified == true)
        #expect(try await wait { (try? image(document)) != before }, "The window didn't redraw")

        let undoManager = try #require(document.undoManager)
        #expect(undoManager.canUndo)
        undoManager.undo()
        var contents = try #require(await send(.contents, url).contents)
        #expect(contents.lanes.isEmpty && contents.events.isEmpty)

        undoManager.redo()
        contents = try #require(await send(.contents, url).contents)
        #expect(contents.lanes.count == 1 && contents.events.first?.lane == "Lane")
    }

    @Test func failedBatchKeepsUnsavedUserEdits() async throws {
        let url = try makeDocument()
        let (document, entry) = try await open(url)
        defer { document.close() }
        entry.modelContext.insert(Lane(name: "Typed by user", color: "#000000"))

        var bad = Timeliner.Operation(.delete, .event)
        bad.target = "missing"
        let response = await send(.apply, url, batch + [bad])
        #expect(response.failure == .failed)
        let contents = try #require(await send(.contents, url).contents)
        #expect(contents.lanes.map(\.name) == ["Typed by user"])
        #expect(contents.events.isEmpty)
    }

    @Test func closedDocumentIsReportedNotOpen() async throws {
        let url = try makeDocument()
        #expect(await send(.contents, url).failure == .notOpen)
    }

    /// The CLI relies on this: while it holds a coordinated write on a closed
    /// document, the app can't get as far as reading the file.
    @Test func openingWaitsForACoordinatedWrite() async throws {
        let url = try makeDocument()
        let started = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var released: Date?
        DispatchQueue.global().async {
            NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: nil) { _ in
                started.signal()
                Thread.sleep(forTimeInterval: 1)
                released = Date()
            }
        }
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { started.wait(); continuation.resume() }
        }
        let (document, _) = try await open(url)
        let opened = Date()
        document.close()
        #expect(try #require(released) <= opened)
    }
}
