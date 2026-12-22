//
//  DocCommands.swift
//  The `doc` commands.
//

import AppKit
import ArgumentParser
import Foundation

struct DocCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "doc", abstract: "Work with whole documents.",
        subcommands: [List.self, New.self, Open.self, Save.self, Show.self, Set.self])

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List the documents open in Timeliner.")
        @OptionGroup var output: OutputOptions
        func run() throws {
            let documents = try AppConnection.openDocuments()
            if output.json { try Output.json(documents) } else { documents.forEach(Output.document) }
        }
    }

    struct New: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Create an empty document file. Doesn't open the app.")
        @Argument(help: "Where to create it. The name must end in .timeliner.") var path: String
        func run() throws {
            let url = Paths.url(path)
            try ClosedDocument(url).create()
            print(url.path(percentEncoded: false))
        }
    }

    struct Open: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Open a document in Timeliner, starting the app if needed.")
        @Argument(help: "The document to open.") var path: String
        @Flag(help: "Don't bring Timeliner to the front.") var background = false
        @OptionGroup var output: OutputOptions
        func run() throws {
            let document = try AppConnection.open(Paths.url(path), background: background)
            if output.json { try Output.json(document) } else { Output.document(document) }
        }
    }

    struct Save: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Save a document that is open in Timeliner.")
        @Option(name: .customLong("as"), help: "Save to a new file, which the open window then uses.") var newPath: String?
        @Flag(help: "Let --as replace an existing file.") var force = false
        @OptionGroup var options: DocumentOptions
        func validate() throws {
            if force && newPath == nil { throw ValidationError("--force only applies to --as.") }
        }
        func run() throws {
            let document = try DocumentClient(options.doc).save(
                as: newPath.map { Paths.url($0).path(percentEncoded: false) }, overwrite: force)
            if options.output.json { try Output.json(document) } else { Output.document(document) }
        }
    }

    struct Show: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Show everything in a document.")
        @OptionGroup var options: DocumentOptions
        func run() throws {
            let contents = try DocumentClient(options.doc).contents()
            if options.output.json { return try Output.json(contents) }
            for (heading, items) in [("Lanes", contents.lanes), ("Events", contents.events), ("Eras", contents.eras)] {
                print("\(heading) (\(items.count))")
                items.forEach(Output.line)
            }
        }
    }

    struct Set: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Change how an open document is displayed.")
        enum Switch: String, ExpressibleByArgument, CaseIterable { case on, off }
        @Option(help: "Show the line marking today's date.") var todayLine: Switch
        @OptionGroup var options: DocumentOptions
        func run() throws {
            let document = try DocumentClient(options.doc).setTodayLine(todayLine == .on)
            if options.output.json { try Output.json(document) } else { Output.document(document) }
        }
    }
}
