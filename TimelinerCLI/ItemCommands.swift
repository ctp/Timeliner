//
//  ItemCommands.swift
//  The `lane`, `event` and `era` commands.
//

import ArgumentParser
import Foundation

struct LaneCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "lane", abstract: "Work with lanes, the tracks that group events.",
        subcommands: [List.self, Get.self, Add.self, Set.self, Delete.self])

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "List lanes in display order.",
            discussion: """
                EXAMPLE

                  timeliner lane list --doc Space.timeliner
                """)
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.list(\.lanes) }
    }

    struct Get: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show one lane.",
            discussion: """
                EXAMPLE

                  timeliner lane get Apollo --doc Space.timeliner --json
                """)
        @Argument(help: "The lane's id or exact name.") var lane: String
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.get(.lane, lane, from: \.lanes) }
    }

    struct Add: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add a lane.",
            discussion: """
                EXAMPLE

                  timeliner lane add --doc Space.timeliner --name Gemini --color "#E74C3C"
                """)
        @Option(help: "The lane's name.") var name: String
        @Option(help: "A hex color such as #3498DB.") var color: String?
        @Option(help: "Display position; lower comes first. Defaults to last.") var order: Int?
        @OptionGroup var options: DocumentOptions
        func run() throws {
            var operation = Operation(.add, .lane)
            (operation.name, operation.color, operation.order) = (name, color, order)
            try options.run([operation])
        }
    }

    struct Set: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change a lane.",
            discussion: """
                EXAMPLE

                  timeliner lane set Apollo --doc Space.timeliner --name Moon --order 0
                """)
        @Argument(help: "The lane's id or exact name.") var lane: String
        @Option(help: "A new name.") var name: String?
        @Option(help: "A hex color such as #3498DB.") var color: String?
        @Option(help: "Display position; lower comes first.") var order: Int?
        @OptionGroup var options: DocumentOptions
        func run() throws {
            var operation = Operation(.set, .lane, target: lane)
            (operation.name, operation.color, operation.order) = (name, color, order)
            try options.run([operation])
        }
    }

    struct Delete: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete a lane. Its events are kept, without a lane.",
            discussion: """
                EXAMPLE

                  timeliner lane delete Apollo --doc Space.timeliner
                """)
        @Argument(help: "The lane's id or exact name.") var lane: String
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.run([Operation(.delete, .lane, target: lane)]) }
    }
}

struct EventCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "event", abstract: "Work with events, which are points in time or spans.",
        subcommands: [List.self, Get.self, Add.self, Set.self, Delete.self])

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "List events by start date.",
            discussion: """
                EXAMPLE

                  timeliner event list --doc Space.timeliner
                """)
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.list(\.events) }
    }

    struct Get: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show one event.",
            discussion: """
                EXAMPLE

                  timeliner event get "Apollo 11" --doc Space.timeliner --json
                """)
        @Argument(help: "The event's id or exact title.") var event: String
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.get(.event, event, from: \.events) }
    }

    struct Add: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add an event. Without --end it is a single point in time.",
            discussion: """
                EXAMPLES

                  timeliner event add --doc Space.timeliner --title Launch \\
                    --start 1969-07-16T09:32 --lane Apollo
                  timeliner event add --doc Space.timeliner --title "Apollo 12" \\
                    --start 1969-11-14 --end 1969-11-24 --lane Apollo \\
                    --description "Second landing"
                """)
        @Option(help: "The event's title.") var title: String
        @Option(help: "The start date, such as 1969, 1969-07, 1969-07-16 or 1969-07-16T09:32.") var start: String
        @Option(help: "The end date, in the same form.") var end: String?
        @Option(help: "The id or exact name of its lane.") var lane: String?
        @Option(help: "A longer description.") var description: String?
        @OptionGroup var options: DocumentOptions
        func run() throws {
            var operation = Operation(.add, .event)
            (operation.title, operation.start, operation.end) = (title, start, end)
            (operation.lane, operation.description) = (lane, description)
            try options.run([operation])
        }
    }

    struct Set: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change an event.",
            discussion: """
                Only the options given are changed. Pass "" to clear --end, --lane or
                --description. Clearing --end makes the event a single point in time.

                EXAMPLES

                  timeliner event set "Apollo 11" --doc Space.timeliner --start 1969-07
                  timeliner event set "Apollo 11" --doc Space.timeliner --end "" --lane ""
                """)
        @Argument(help: "The event's id or exact title.") var event: String
        @Option(help: "A new title.") var title: String?
        @Option(help: "The start date, such as 1969, 1969-07, 1969-07-16 or 1969-07-16T09:32.") var start: String?
        @Option(help: "The end date, in the same form.") var end: String?
        @Option(help: "The id or exact name of its lane.") var lane: String?
        @Option(help: "A longer description.") var description: String?
        @OptionGroup var options: DocumentOptions
        func run() throws {
            var operation = Operation(.set, .event, target: event)
            (operation.title, operation.start, operation.end) = (title, start, end)
            (operation.lane, operation.description) = (lane, description)
            try options.run([operation])
        }
    }

    struct Delete: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete an event.",
            discussion: """
                EXAMPLE

                  timeliner event delete "Apollo 11" --doc Space.timeliner
                """)
        @Argument(help: "The event's id or exact title.") var event: String
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.run([Operation(.delete, .event, target: event)]) }
    }
}

struct EraCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "era", abstract: "Work with eras, the date ranges shown behind all lanes.",
        subcommands: [List.self, Get.self, Add.self, Set.self, Delete.self])

    struct List: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "List eras.",
            discussion: """
                EXAMPLE

                  timeliner era list --doc Space.timeliner
                """)
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.list(\.eras) }
    }

    struct Get: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show one era.",
            discussion: """
                EXAMPLE

                  timeliner era get "Space Race" --doc Space.timeliner --json
                """)
        @Argument(help: "The era's id or exact name.") var era: String
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.get(.era, era, from: \.eras) }
    }

    struct Add: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add an era.",
            discussion: """
                Eras with order 0, the default, are listed first, sorted by date. Eras with a
                higher order come after them, in ascending order. In the timeline, eras that
                would collide are stacked automatically, shorter ones above longer ones.

                EXAMPLE

                  timeliner era add --doc Space.timeliner --name "Shuttle Era" \\
                    --start 1981 --end 2011
                """)
        @Option(help: "The era's name.") var name: String
        @Option(help: "The start date, such as 1969, 1969-07, 1969-07-16 or 1969-07-16T09:32.") var start: String
        @Option(help: "The end date, in the same form.") var end: String
        @Option(help: "0 sorts by date; higher numbers come after those, in order.") var order: Int?
        @OptionGroup var options: DocumentOptions
        func run() throws {
            var operation = Operation(.add, .era)
            (operation.name, operation.start, operation.end, operation.order) = (name, start, end, order)
            try options.run([operation])
        }
    }

    struct Set: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change an era.",
            discussion: """
                Eras with order 0, the default, are listed first, sorted by date. Eras with a
                higher order come after them, in ascending order. In the timeline, eras that
                would collide are stacked automatically, shorter ones above longer ones.

                EXAMPLE

                  timeliner era set "Space Race" --doc Space.timeliner --end 1976 --order 1
                """)
        @Argument(help: "The era's id or exact name.") var era: String
        @Option(help: "A new name.") var name: String?
        @Option(help: "The start date, such as 1969, 1969-07, 1969-07-16 or 1969-07-16T09:32.") var start: String?
        @Option(help: "The end date, in the same form.") var end: String?
        @Option(help: "0 sorts by date; higher numbers come after those, in order.") var order: Int?
        @OptionGroup var options: DocumentOptions
        func run() throws {
            var operation = Operation(.set, .era, target: era)
            (operation.name, operation.start, operation.end, operation.order) = (name, start, end, order)
            try options.run([operation])
        }
    }

    struct Delete: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete an era.",
            discussion: """
                EXAMPLE

                  timeliner era delete "Space Race" --doc Space.timeliner
                """)
        @Argument(help: "The era's id or exact name.") var era: String
        @OptionGroup var options: DocumentOptions
        func run() throws { try options.run([Operation(.delete, .era, target: era)]) }
    }
}
