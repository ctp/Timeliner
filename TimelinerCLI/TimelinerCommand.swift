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
            A timeline is a .timeliner document. It contains events, which are single \
            points in time or spans with an end date; lanes, the horizontal tracks that \
            group events; and eras, named date ranges shown behind all lanes.

            The Timeliner app only displays timelines. All editing is done with this tool.

            QUICK START

              timeliner doc new Space.timeliner
              timeliner lane add --doc Space.timeliner --name Apollo --color "#3498DB"
              timeliner event add --doc Space.timeliner --title "Apollo 11" \\
                --start 1969-07-16 --end 1969-07-24 --lane Apollo
              timeliner era add --doc Space.timeliner --name "Space Race" \\
                --start 1957 --end 1975
              timeliner doc show --doc Space.timeliner
              timeliner doc open Space.timeliner

            For more than a few edits, use 'timeliner apply', which makes them all at once \
            from JSON. See 'timeliner help apply'.

            CHOOSING A DOCUMENT

            --doc takes a file path, which always works, or the name or id of a document \
            open in the app. It can be left out when exactly one document is open.

            WHEN CHANGES ARE SAVED

            Closed document: edited and saved immediately. The app isn't started.
            Open document: its window updates right away, and each command is one undo \
            step. It is saved by 'timeliner doc save', or when its window is closed.

            DATES

            Write as much of a date as is known: 2026, 2026-02, 2026-02-13 or \
            2026-02-13T14:30 (local time).

            NAMES AND IDS

            Commands that get, change or delete an item take its exact name or its id. If \
            several items share the name, the command fails and lists their ids. Adding an \
            item prints its new id.

            SCRIPTS AND AI AGENTS

            Add --json for JSON output. Errors go to standard error with a nonzero exit \
            status. An edit that fails changes nothing.

            If a command ends with exit status 137 and no message, macOS stopped it. Check \
            the document, then run the command again if the change is missing.

            In a sandbox, only the help may work: other commands need macOS services that \
            sandboxes often block. Ask the user to approve running timeliner outside the \
            sandbox. Some apps, including the ChatGPT app, may have no way to do that; give \
            the user the commands to run in Terminal instead.

            The examples assume 'timeliner' is on your PATH. If it isn't, use the full path \
            to the tool, which is Contents/Helpers/timeliner inside Timeliner.app.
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

    func get(_ type: ItemType, _ target: String, from items: KeyPath<DocumentContents, [Item]>) throws {
        let kind = type.rawValue
        let all = try DocumentClient(doc).contents()[keyPath: items]
        let matches = UUID(uuidString: target).map { id in all.filter { $0.id == id } }.flatMap { $0.isEmpty ? nil : $0 }
            ?? all.filter { ($0.name ?? $0.title) == target }
        guard let item = matches.first else { 
            throw AutomationError("No \(kind) named \"\(target)\". Names must match exactly; see 'timeliner \(kind) list'.")
         }
        guard matches.count == 1 else {
            throw AutomationError("\(matches.count) \(kind)s are named \"\(target)\". Use an id: "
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
            The input is an array of edits. Either all of them are made or none are, and \
            later edits can use lanes added by earlier ones.

            EXAMPLE

              echo '[
                {"op": "add", "type": "lane", "name": "Gemini", "color": "#E74C3C"},
                {"op": "add", "type": "event", "title": "Gemini 4", "lane": "Gemini",
                 "start": "1965-06-03", "end": "1965-06-07"},
                {"op": "set", "type": "event", "target": "Apollo 11", "end": null},
                {"op": "set", "type": "lane", "target": "Apollo", "name": "Moon"},
                {"op": "delete", "type": "era", "target": "Space Race"}
              ]' | timeliner apply - --doc Space.timeliner

            For longer input, or text with apostrophes, put the JSON in a file and give \
            its name in place of the dash.

            EDITS

            op: add, set or delete
            type: lane, event or era
            target: the item's exact name or id, for set and delete

            FIELDS

            lane: name, color, order
            event: title, start, end, lane, description
            era: name, start, end, order

            Adding needs a lane's name; an event's title and start; or an era's name, start \
            and end. null or "" clears an event's end, lane or description.

            OUTPUT

            One line for each edit, in order, with the item's id and name. With --json, an \
            array of the items in the same order.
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
            for (operation, item) in zip(operations, items) { Output.batchEdited(operation.op, item) }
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
