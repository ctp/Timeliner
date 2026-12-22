//
//  StandardSuite.swift
//  Timeliner
//

import AppKit
import SwiftData

extension NSDocument {
    /// SwiftData edits don't set `isDocumentEdited`.
    @objc var hasUnsavedTimelineChanges: Bool {
        isDocumentEdited || DocumentRegistry.shared.entry(for: self)?.modelContext.hasChanges == true
    }
}

/// What the existing AppleScript commands need from the registry.
extension DocumentRegistry {
    var allEntries: [Entry] { entries }
    var mostRecentEntry: Entry? { entries.last }
    var count: Int { entries.count }

    func nsDocument(for id: UUID) -> NSDocument? {
        entries.first { $0.id == id }?.document
    }

    /// Entries read their URL from the document, which Save As has already updated.
    func updateFileURL(_ url: URL, for id: UUID) {}
}
