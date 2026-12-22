//
//  TimelinerCommand.swift
//  The `timeliner` command-line tool.
//

import ArgumentParser
import Foundation

@main
struct TimelinerCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "timeliner",
        abstract: "Create, read and edit Timeliner documents.",
        discussion: """
            Documents open in Timeliner are edited live. Closed documents are edited \
            directly, without opening the app. Open documents aren't written to disk \
            until they are saved; closed documents are saved immediately.

            Dates can be 2026, 2026-02, 2026-02-13 or 2026-02-13T14:30 (local time).
            """,
        subcommands: [DocCommand.self, LaneCommand.self, EventCommand.self, EraCommand.self, ApplyCommand.self]
    )
}

struct OutputOptions: ParsableArguments {
    @Flag(name: .long, help: "Print JSON.")
    var json = false
}

struct DocumentOptions: ParsableArguments {
    @Option(name: .long, help: "The document: a path, or the name or id of an open document. Optional when exactly one is open.")
    var doc: String?

    @OptionGroup var output: OutputOptions

    /// Runs edits and prints the affected items.
    func run(_ operations: [Operation]) throws {
        let items = try DocumentClient(doc).apply(operations)
        if output.json {
            // `apply` always prints an array; single edits print one object.
            try Output.json(items[0])
        } else {
            for (operation, item) in zip(operations, items) { Output.edited(operation.op, item) }
        }
    }

    func list(_ items: KeyPath<DocumentContents, [Item]>) throws {
        let items = try DocumentClient(doc).contents()[keyPath: items]
        if output.json { try Output.json(items) } else { items.forEach(Output.line) }
    }

    func get(_ target: String, from items: KeyPath<DocumentContents, [Item]>) throws {
        let all = try DocumentClient(doc).contents()[keyPath: items]
        let matches = UUID(uuidString: target).map { id in all.filter { $0.id == id } }.flatMap { $0.isEmpty ? nil : $0 }
            ?? all.filter { ($0.name ?? $0.title) == target }
        guard let item = matches.first else { throw AutomationError("Nothing named \"\(target)\".") }
        guard matches.count == 1 else {
            throw AutomationError("\(matches.count) items are named \"\(target)\". Use an id: "
                + matches.map(\.id.uuidString).joined(separator: ", ") + ".")
        }
        if output.json { try Output.json(item) } else { Output.details(item) }
    }
}

// MARK: - apply

struct ApplyCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "apply",
        abstract: "Apply many edits at once from JSON.",
        discussion: """
            The input is an array of edits. Either all of them are applied or none are. \
            Later edits can refer to lanes added by earlier ones. Example:

            [{"op": "add", "type": "lane", "name": "Apollo", "color": "#3498DB"},
             {"op": "add", "type": "event", "title": "Apollo 11", "start": "1969-07-16", "end": "1969-07-24", "lane": "Apollo"},
             {"op": "set", "type": "event", "target": "Launch", "end": null},
             {"op": "delete", "type": "era", "target": "Space Race"}]

            Fields: lane = name, color, order. event = title, start, end, lane, description. \
            era = name, start, end, order. Null clears end, lane or description.
            """
    )

    @Argument(help: "A JSON file, or - to read standard input.")
    var file: String

    @OptionGroup var options: DocumentOptions

    func run() throws {
        let data = file == "-"
            ? try FileHandle.standardInput.readToEnd() ?? Data()
            : try Data(contentsOf: Paths.url(file))
        let operations: [Operation]
        do {
            operations = try JSONDecoder().decode([Operation].self, from: data)
        } catch {
            throw AutomationError("The input isn't valid: \(Self.explain(error))")
        }
        guard !operations.isEmpty else { throw AutomationError("The input has no edits.") }
        let items = try DocumentClient(options.doc).apply(operations)
        if options.output.json {
            try Output.json(items)
        } else {
            for (operation, item) in zip(operations, items) { Output.edited(operation.op, item) }
        }
    }

    private static func explain(_ error: any Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        let context: DecodingError.Context? = switch error {
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .keyNotFound(_, let c), .dataCorrupted(let c): c
        @unknown default: nil
        }
        guard let context else { return error.localizedDescription }
        let place = context.codingPath.map { $0.intValue.map { "edit \($0 + 1)" } ?? "\"\($0.stringValue)\"" }
        let detail = if case .keyNotFound(let key, _) = error { "\"\(key.stringValue)\" is missing." } else { context.debugDescription }
        return (place.isEmpty ? "" : place.joined(separator: ", ") + ": ") + detail
    }
}
