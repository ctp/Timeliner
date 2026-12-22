//
//  CommandHandler.swift
//  Timeliner
//

import AppKit
import Foundation
import SwiftData

/// Carries out CLI requests against the documents open in this app.
@MainActor
enum CommandHandler {
    private struct NotOpen: Error {}

    static func handle(_ request: AutomationRequest) async -> AutomationResponse {
        do {
            return try await perform(request)
        } catch is NotOpen {
            return AutomationResponse(failure: .notOpen, message: "\(request.document ?? "The document") is not open.")
        } catch {
            return AutomationResponse(failure: .failed, message: error.localizedDescription)
        }
    }

    private static func perform(_ request: AutomationRequest) async throws -> AutomationResponse {
        var response = AutomationResponse()
        if request.command == .list {
            response.documents = DocumentRegistry.shared.entries.map(describe)
            return response
        }

        let entry = try resolve(request.document)
        let store = DocumentStore(context: entry.modelContext)

        switch request.command {
        case .list:
            break
        case .contents:
            response.contents = try store.contents()
        case .apply:
            response.items = try apply(request.operations ?? [], to: entry, store: store)
        case .save:
            try await save(entry, as: request.saveAs, overwrite: request.overwrite ?? false)
        case .setTodayLine:
            DocumentRegistry.shared.setShowTodayLine(request.todayLine ?? true, for: entry.id)
        }
        response.documents = DocumentRegistry.shared.entries.filter { $0.id == entry.id }.map(describe)
        return response
    }

    // MARK: - Commands

    private static func apply(_ operations: [Operation], to entry: DocumentRegistry.Entry,
                              store: DocumentStore) throws -> [Item] {
        // Finish pending changes first so they stay outside this undo step.
        let undoManager = entry.modelContext.undoManager
        entry.modelContext.processPendingChanges()
        undoManager?.beginUndoGrouping()
        defer {
            entry.modelContext.processPendingChanges()
            undoManager?.setActionName("Timeline Edit")
            undoManager?.endUndoGrouping()
        }
        return try store.apply(operations)
    }

    private static func save(_ entry: DocumentRegistry.Entry, as path: String?, overwrite: Bool) async throws {
        guard let document = entry.document else {
            throw AutomationError("The document isn't ready to be saved yet. Try again.")
        }
        let type = document.fileType ?? "com.timeliner.document"

        if let path {
            let url = URL(filePath: path).standardizedFileURL
            guard url.pathExtension == "timeliner" else {
                throw AutomationError("The file name must end in .timeliner.")
            }
            if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                guard overwrite else {
                    throw AutomationError("\(url.path(percentEncoded: false)) already exists. Use --force to replace it.")
                }
                if NSDocumentController.shared.document(for: url) != nil {
                    throw AutomationError("\(url.path(percentEncoded: false)) is open in Timeliner, so it can't be replaced.")
                }
            }
            try await document.save(to: url, ofType: type, for: .saveAsOperation)
        } else {
            guard let url = document.fileURL else {
                throw AutomationError("\"\(document.displayName ?? "Untitled")\" has never been saved. Use --as to choose a file.")
            }
            try await document.save(to: url, ofType: type, for: .saveOperation)
        }
    }

    // MARK: - Finding documents

    /// Finds a document by path, id or name. Nil means the only open document.
    private static func resolve(_ target: String?) throws -> DocumentRegistry.Entry {
        let entries = DocumentRegistry.shared.entries
        guard let target else {
            switch entries.count {
            case 1: return entries[0]
            case 0: throw AutomationError("No document is open. Use --doc to name one.")
            default: throw AutomationError("\(entries.count) documents are open. Use --doc to choose one.")
            }
        }

        if target.hasPrefix("/") {
            let path = canonicalPath(URL(filePath: target))
            if let entry = entries.first(where: { $0.fileURL.map(canonicalPath) == path }) { return entry }
            // Open in AppKit but without a registered context: still loading.
            // Reporting "not open" would invite a second writer.
            if NSDocumentController.shared.documents.contains(where: { $0.fileURL.map(canonicalPath) == path }) {
                throw AutomationError("Timeliner is still opening \(target). Try again.")
            }
            throw NotOpen()
        }

        if let id = UUID(uuidString: target), let entry = entries.first(where: { $0.id == id }) { return entry }
        let matches = entries.filter { name(of: $0) == target || name(of: $0) == target + ".timeliner" }
        switch matches.count {
        case 1: return matches[0]
        case 0: throw NotOpen()
        default: throw AutomationError("\(matches.count) open documents are named \"\(target)\". Use a path or an id from `timeliner doc list`.")
        }
    }

    private static func canonicalPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path(percentEncoded: false)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
    }

    private static func name(of entry: DocumentRegistry.Entry) -> String {
        entry.document?.displayName ?? "Untitled"
    }

    private static func describe(_ entry: DocumentRegistry.Entry) -> OpenDocument {
        OpenDocument(
            id: entry.id,
            name: name(of: entry),
            // `path` has no trailing slash, unlike path(percentEncoded:) for a package.
            path: entry.fileURL?.standardizedFileURL.path,
            modified: entry.document?.hasUnsavedTimelineChanges ?? entry.modelContext.hasChanges,
            todayLine: entry.showTodayLine
        )
    }
}
