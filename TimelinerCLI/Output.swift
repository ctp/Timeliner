//
//  Output.swift
//  Text and JSON printing.
//

import Foundation

enum Output {
    static func json(_ value: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        print(String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    /// Adding prints only the new id, so scripts can capture it.
    static func edited(_ action: Operation.Action, _ item: Item) {
        switch action {
        case .add: print(item.id)
        case .set: line(item)
        case .delete: print("Deleted \(item.type.rawValue) \"\(item.name ?? item.title ?? "")\"")
        }
    }

    /// In a batch, each line says what happened to which item.
    static func batchEdited(_ action: Operation.Action, _ item: Item) {
        let verb = switch action { case .add: "Added"; case .set: "Changed"; case .delete: "Deleted" }
        print("\(item.id)  \(verb) \(item.type.rawValue) \"\(item.name ?? item.title ?? "")\"")
    }

    static func line(_ item: Item) {
        var parts = [item.id.uuidString, item.name ?? item.title ?? ""]
        if let start = item.start { parts.append(item.end.map { "\(start) – \($0)" } ?? start) }
        if let lane = item.lane { parts.append("[\(lane)]") }
        if let color = item.color { parts.append(color) }
        print(parts.joined(separator: "  "))
    }

    static func details(_ item: Item) {
        let fields: [(String, String?)] = [
            ("id", item.id.uuidString), ("name", item.name), ("title", item.title), ("start", item.start),
            ("end", item.end), ("lane", item.lane), ("color", item.color), ("order", item.order.map(String.init)),
            ("description", item.description),
        ]
        for case (let label, let value?) in fields { print("\(label): \(value)") }
    }

    static func document(_ document: OpenDocument) {
        print([document.id.uuidString, document.name, document.path ?? "(never saved)", document.modified ? "(unsaved changes)" : nil]
            .compactMap { $0 }.joined(separator: "  "))
    }
}

enum Paths {
    static func url(_ path: String) -> URL {
        URL(filePath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }
}
