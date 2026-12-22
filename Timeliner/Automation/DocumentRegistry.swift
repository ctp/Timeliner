//
//  DocumentRegistry.swift
//  Timeliner
//

import AppKit
import Foundation
import SwiftData

/// Maps open documents to their SwiftData ModelContexts.
///
/// SwiftUI's DocumentGroup keeps the ModelContext in the view layer and the
/// NSDocument in AppKit. ContentView registers the pair here so automation can
/// edit the live document.
@MainActor
final class DocumentRegistry {
    static let shared = DocumentRegistry()

    struct Entry {
        let id: UUID
        let modelContext: ModelContext
        weak var document: NSDocument?
        /// Whether the today line is visible for this document.
        var showTodayLine: Bool = true

        /// File URL of the .timeliner package, nil for untitled documents.
        var fileURL: URL? { document?.fileURL }
    }

    /// Posted when showTodayLine is changed by automation. The object is the entry's id.
    static let showTodayLineChangedNotification = Notification.Name("DocumentRegistryShowTodayLineChanged")

    private(set) var entries: [Entry] = []

    private init() {}

    /// Registers a document's ModelContext, or updates its document if already registered.
    @discardableResult
    func register(context: ModelContext, document: NSDocument?) -> UUID {
        if let index = entries.firstIndex(where: { $0.modelContext === context }) {
            if let document { entries[index].document = document }
            return entries[index].id
        }
        let entry = Entry(id: UUID(), modelContext: context, document: document)
        entries.append(entry)
        return entry.id
    }

    func unregister(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    func entry(for document: NSDocument) -> Entry? {
        entries.first { $0.document === document }
    }

    func showTodayLine(for id: UUID) -> Bool {
        entries.first { $0.id == id }?.showTodayLine ?? true
    }

    /// Records the today line setting. Pass `notify: false` when the view itself made the change.
    func setShowTodayLine(_ value: Bool, for id: UUID, notify: Bool = true) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].showTodayLine = value
        if notify {
            NotificationCenter.default.post(name: Self.showTodayLineChangedNotification, object: id)
        }
    }
}
