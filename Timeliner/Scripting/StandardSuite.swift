//
//  StandardSuite.swift
//  Timeliner
//
//  The two places where Cocoa's built-in document scripting needs help with
//  SwiftUI's DocumentGroup. Everything else in Timeliner.sdef is Cocoa's own.
//

import AppKit
import SwiftData

extension NSDocument {
    /// `modified` in AppleScript. SwiftData edits don't set `isDocumentEdited`.
    @objc var hasUnsavedTimelineChanges: Bool {
        isDocumentEdited || DocumentRegistry.shared.entry(for: self)?.modelContext.hasChanges == true
    }
}

/// `make new document`. Cocoa's version creates a document without a window,
/// which leaves it without the ModelContext that SwiftUI sets up on display.
@MainActor
@objc(TimelinerCreateCommand)
final class TimelinerCreateCommand: NSCreateCommand {
    override func performDefaultImplementation() -> Any? {
        guard createClassDescription.className == "document" else {
            return super.performDefaultImplementation()
        }
        let document: NSDocument
        do {
            document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
        } catch {
            fail(error.localizedDescription)
            return nil
        }
        suspendExecution()
        Task {
            for _ in 0..<100 where DocumentRegistry.shared.entry(for: document) == nil {
                try? await Task.sleep(for: .milliseconds(50))
            }
            if DocumentRegistry.shared.entry(for: document) == nil {
                fail("The new document didn't become ready in time.")
                resumeExecution(withResult: nil)
            } else {
                resumeExecution(withResult: document.objectSpecifier)
            }
        }
        return nil
    }

    private func fail(_ message: String) {
        scriptErrorNumber = errOSAGeneralError
        scriptErrorString = message
    }
}
