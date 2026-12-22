//
//  DocumentClient.swift
//  Chooses between the running app and direct file access.
//

import Foundation

/// One document, wherever it currently lives.
struct DocumentClient {
    private let target: String?
    /// Set when the target names a file, so it can be edited while closed.
    private let file: URL?

    init(_ target: String?) {
        guard let target else {
            self.target = nil
            file = nil
            return
        }
        let url = Paths.url(target)
        if target.contains("/") || target.hasSuffix(".timeliner") && FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            self.target = url.path(percentEncoded: false)
            file = url
        } else {
            self.target = target
            file = nil
        }
    }

    func contents() throws -> DocumentContents {
        let request = AutomationRequest(.contents, document: target)
        if let contents = try AppConnection.send(request)?.contents { return contents }
        return try closedDocument().contents()
    }

    func apply(_ operations: [Operation]) throws -> [Item] {
        var request = AutomationRequest(.apply, document: target)
        request.operations = operations
        if let items = try AppConnection.send(request)?.items { return items }
        return try closedDocument().apply(operations)
    }

    func save(as path: String?, overwrite: Bool) throws -> OpenDocument {
        var request = AutomationRequest(.save, document: target)
        request.saveAs = path
        request.overwrite = overwrite
        return try openOnly(request, "Closed documents are always saved already.")
    }

    func setTodayLine(_ visible: Bool) throws -> OpenDocument {
        var request = AutomationRequest(.setTodayLine, document: target)
        request.todayLine = visible
        return try openOnly(request, "The today line belongs to an open window.")
    }

    private func openOnly(_ request: AutomationRequest, _ reason: String) throws -> OpenDocument {
        guard let document = try AppConnection.send(request)?.documents?.first else {
            throw AutomationError("\(target ?? "The document") isn't open in Timeliner. \(reason)")
        }
        return document
    }

    private func closedDocument() throws -> ClosedDocument {
        guard let file else {
            // Not open and no such file here: report it as a missing file.
            if let target, target.hasSuffix(".timeliner") { return ClosedDocument(Paths.url(target)) }
            throw AutomationError(target.map { "No open document is named \"\($0)\". For a closed document, give its path; 'timeliner doc list' shows open ones." }
                ?? "No document is open. Use --doc with the path of a .timeliner file.")
        }
        return ClosedDocument(file)
    }
}
