//
//  AutomationProtocol.swift
//  Shared by the app and the `timeliner` command-line tool.
//

import Foundation

/// An error with a message meant for the person or agent running the CLI.
nonisolated struct AutomationError: Error, LocalizedError, Equatable {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

nonisolated enum ItemType: String, Codable, Sendable, CaseIterable {
    case lane, event, era
}

/// One edit. This is also the element format of `timeliner apply` input.
///
/// Text fields use nil for "not mentioned". An empty string (or JSON null)
/// clears a field that can be empty: `end`, `description` and `lane` of an event.
nonisolated struct Operation: Codable, Equatable, Sendable {
    enum Action: String, Codable, Sendable { case add, set, delete }

    var op: Action
    var type: ItemType
    /// UUID or exact name/title of the item to change. Used by `set` and `delete`.
    var target: String?

    var name: String?
    var title: String?
    var description: String?
    var start: String?
    var end: String?
    var lane: String?
    var color: String?
    var order: Int?

    init(_ op: Action, _ type: ItemType, target: String? = nil) {
        self.op = op
        self.type = type
        self.target = target
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case op, type, target, name, title, description, start, end, lane, color, order
    }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        // A misspelled field must fail rather than be dropped.
        let known = Set(CodingKeys.allCases.map(\.rawValue))
        let unknown = try decoder.container(keyedBy: AnyKey.self).allKeys
            .map(\.stringValue).filter { !known.contains($0) }.sorted()
        guard unknown.isEmpty else {
            throw AutomationError("Unknown field \(unknown.map { "\"\($0)\"" }.joined(separator: ", ")). "
                + "Known fields: \(CodingKeys.allCases.map(\.rawValue).joined(separator: ", ")).")
        }

        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String? {
            guard c.contains(key) else { return nil }
            return try c.decodeNil(forKey: key) ? "" : c.decode(String.self, forKey: key)
        }
        op = try c.decode(Action.self, forKey: .op)
        type = try c.decode(ItemType.self, forKey: .type)
        target = try text(.target)
        name = try text(.name)
        title = try text(.title)
        description = try text(.description)
        start = try text(.start)
        end = try text(.end)
        lane = try text(.lane)
        color = try text(.color)
        order = try c.decodeIfPresent(Int.self, forKey: .order)
    }
}

/// A lane, event or era as reported to CLI users.
nonisolated struct Item: Codable, Equatable, Sendable {
    var type: ItemType
    var id: UUID
    var name: String?
    var title: String?
    var description: String?
    var start: String?
    var end: String?
    var lane: String?
    var laneID: UUID?
    var color: String?
    var order: Int?
}

nonisolated struct DocumentContents: Codable, Equatable, Sendable {
    var lanes: [Item]
    var events: [Item]
    var eras: [Item]
}

nonisolated struct OpenDocument: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var path: String?
    var modified: Bool
    var todayLine: Bool
}

nonisolated struct AutomationRequest: Codable, Sendable {
    enum Command: String, Codable, Sendable {
        case list, contents, apply, save, setTodayLine
    }

    var command: Command
    /// Path, name or id of an open document. Nil means the only open one.
    var document: String?
    var operations: [Operation]?
    var saveAs: String?
    var overwrite: Bool?
    var todayLine: Bool?

    init(_ command: Command, document: String? = nil) {
        self.command = command
        self.document = document
    }
}

nonisolated struct AutomationResponse: Codable, Sendable {
    enum Failure: String, Codable, Sendable {
        /// The app does not have this document open, so the caller may edit the file.
        case notOpen
        case failed
    }

    var failure: Failure?
    var message: String?
    var documents: [OpenDocument]?
    var contents: DocumentContents?
    var items: [Item]?

    init() {}
    init(failure: Failure, message: String) {
        self.failure = failure
        self.message = message
    }
}
