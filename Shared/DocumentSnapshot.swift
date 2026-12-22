//
//  DocumentSnapshot.swift
//  Shared by the app and the `timeliner` command-line tool.
//

import Foundation

/// A value-type copy of a document that edits are tried on first.
///
/// Operations run here before anything touches SwiftData, so a batch with a
/// mistake in it changes nothing, and unsaved edits the user made in the app
/// are never rolled back.
struct DocumentSnapshot {
    struct LaneRecord { var id: UUID; var name: String; var color: String; var order: Int }
    struct EventRecord {
        var id: UUID
        var title: String
        var description: String?
        var start: FlexibleDate
        var end: FlexibleDate?
        var laneID: UUID?
    }
    struct EraRecord { var id: UUID; var name: String; var start: FlexibleDate; var end: FlexibleDate; var order: Int }

    var lanes: [LaneRecord] = []
    var events: [EventRecord] = []
    var eras: [EraRecord] = []

    /// Items added or changed since the snapshot was taken.
    private(set) var touched: Set<UUID> = []
    private(set) var deleted: Set<UUID> = []

    // MARK: - Reading

    var contents: DocumentContents {
        DocumentContents(
            lanes: lanes.sorted { ($0.order, $0.name) < ($1.order, $1.name) }.map(item),
            events: events.sorted { ($0.start.asDate, $0.title) < ($1.start.asDate, $1.title) }.map(item),
            eras: eras.sorted { ($0.order, $0.start.asDate) < ($1.order, $1.start.asDate) }.map(item)
        )
    }

    private func item(_ lane: LaneRecord) -> Item {
        var item = Item(type: .lane, id: lane.id)
        item.name = lane.name
        item.color = lane.color
        item.order = lane.order
        return item
    }

    private func item(_ event: EventRecord) -> Item {
        var item = Item(type: .event, id: event.id)
        item.title = event.title
        item.description = event.description
        item.start = event.start.isoString
        item.end = event.end?.isoString
        item.laneID = event.laneID
        item.lane = event.laneID.flatMap { id in lanes.first { $0.id == id }?.name }
        return item
    }

    private func item(_ era: EraRecord) -> Item {
        var item = Item(type: .era, id: era.id)
        item.name = era.name
        item.start = era.start.isoString
        item.end = era.end.isoString
        item.order = era.order
        return item
    }

    // MARK: - Editing

    /// Applies every operation in order, naming the failing one in the error.
    mutating func apply(_ operations: [Operation]) throws -> [Item] {
        var items: [Item] = []
        for (index, operation) in operations.enumerated() {
            do {
                items.append(try apply(operation))
            } catch let error as AutomationError where operations.count > 1 {
                throw AutomationError("Operation \(index + 1) of \(operations.count): \(error.message) Nothing was changed.")
            }
        }
        return items
    }

    private mutating func apply(_ operation: Operation) throws -> Item {
        try checkFields(operation)
        switch operation.type {
        case .lane: return try applyLane(operation)
        case .event: return try applyEvent(operation)
        case .era: return try applyEra(operation)
        }
    }

    private func checkFields(_ o: Operation) throws {
        let given: [(String, Bool)] = [
            ("name", o.name != nil), ("title", o.title != nil), ("description", o.description != nil),
            ("start", o.start != nil), ("end", o.end != nil), ("lane", o.lane != nil),
            ("color", o.color != nil), ("order", o.order != nil),
        ]
        let allowed: Set<String>
        switch (o.op, o.type) {
        case (.delete, _): allowed = []
        case (_, .lane): allowed = ["name", "color", "order"]
        case (_, .event): allowed = ["title", "description", "start", "end", "lane"]
        case (_, .era): allowed = ["name", "start", "end", "order"]
        }
        let used = given.filter(\.1).map(\.0)
        if let bad = used.first(where: { !allowed.contains($0) }) {
            throw AutomationError("\"\(bad)\" can't be used to \(o.op.rawValue) \(o.type == .lane ? "a" : "an") \(o.type.rawValue).")
        }
        switch o.op {
        case .add:
            if o.target != nil { throw AutomationError("\"target\" can't be used with add.") }
        case .set:
            if used.isEmpty { throw AutomationError("Nothing to change: give at least one field to set.") }
            fallthrough
        case .delete:
            if (o.target ?? "").isEmpty { throw AutomationError("\(o.op.rawValue) needs a target: the \(o.type.rawValue)'s id or exact name.") }
        }
    }

    private mutating func applyLane(_ o: Operation) throws -> Item {
        var lane: LaneRecord
        switch o.op {
        case .add:
            lane = LaneRecord(id: UUID(), name: try required(o.name, "name"), color: "#999999",
                              order: (lanes.map(\.order).max() ?? -1) + 1)
        case .set:
            lane = lanes[try index(of: o.target!, .lane)]
        case .delete:
            let removed = lanes.remove(at: try index(of: o.target!, .lane))
            // Matches the model's nullify rule: events survive without a lane.
            for i in events.indices where events[i].laneID == removed.id { events[i].laneID = nil }
            markDeleted(removed.id)
            return item(removed)
        }
        if o.name != nil { lane.name = try required(o.name, "name") }
        if let color = o.color { lane.color = try Self.parseColor(color) }
        if let order = o.order { lane.order = order }
        replace(lane, in: \.lanes, id: \.id)
        return item(lane)
    }

    private mutating func applyEvent(_ o: Operation) throws -> Item {
        var event: EventRecord
        switch o.op {
        case .add:
            event = EventRecord(id: UUID(), title: try required(o.title, "title"),
                                start: try Self.parseDate(required(o.start, "start")))
        case .set:
            event = events[try index(of: o.target!, .event)]
        case .delete:
            let removed = events.remove(at: try index(of: o.target!, .event))
            markDeleted(removed.id)
            return item(removed)
        }
        if o.title != nil { event.title = try required(o.title, "title") }
        if let description = o.description { event.description = description.isEmpty ? nil : description }
        if o.start != nil { event.start = try Self.parseDate(required(o.start, "start")) }
        if let end = o.end { event.end = end.isEmpty ? nil : try Self.parseDate(end) }
        if o.start != nil || o.end != nil, let end = event.end { try Self.checkOrder(event.start, end) }
        if let lane = o.lane { event.laneID = lane.isEmpty ? nil : lanes[try index(of: lane, .lane)].id }
        replace(event, in: \.events, id: \.id)
        return item(event)
    }

    private mutating func applyEra(_ o: Operation) throws -> Item {
        var era: EraRecord
        switch o.op {
        case .add:
            era = EraRecord(id: UUID(), name: try required(o.name, "name"),
                            start: try Self.parseDate(required(o.start, "start")),
                            end: try Self.parseDate(required(o.end, "end")), order: 0)
        case .set:
            era = eras[try index(of: o.target!, .era)]
        case .delete:
            let removed = eras.remove(at: try index(of: o.target!, .era))
            markDeleted(removed.id)
            return item(removed)
        }
        if o.name != nil { era.name = try required(o.name, "name") }
        if o.start != nil { era.start = try Self.parseDate(required(o.start, "start")) }
        if o.end != nil { era.end = try Self.parseDate(required(o.end, "end")) }
        if o.start != nil || o.end != nil { try Self.checkOrder(era.start, era.end) }
        if let order = o.order {
            // The layout engine drops eras with a negative order.
            guard order >= 0 else { throw AutomationError("An era's order must be 0 (sort by date) or higher.") }
            era.order = order
        }
        replace(era, in: \.eras, id: \.id)
        return item(era)
    }

    // MARK: - Helpers

    private mutating func replace<T>(_ record: T, in list: WritableKeyPath<Self, [T]>, id: KeyPath<T, UUID>) {
        if let i = self[keyPath: list].firstIndex(where: { $0[keyPath: id] == record[keyPath: id] }) {
            self[keyPath: list][i] = record
        } else {
            self[keyPath: list].append(record)
        }
        touched.insert(record[keyPath: id])
    }

    private mutating func markDeleted(_ id: UUID) {
        touched.remove(id)
        deleted.insert(id)
    }

    /// Finds an item by UUID, then by exact name. A shared name is an error, not a guess.
    private func index(of target: String, _ type: ItemType) throws -> Int {
        let entries: [(UUID, String)] = switch type {
        case .lane: lanes.map { ($0.id, $0.name) }
        case .event: events.map { ($0.id, $0.title) }
        case .era: eras.map { ($0.id, $0.name) }
        }
        if let id = UUID(uuidString: target), let i = entries.firstIndex(where: { $0.0 == id }) { return i }
        let matches = entries.indices.filter { entries[$0].1 == target }
        switch matches.count {
        case 1: return matches[0]
        case 0: 
            throw AutomationError("No \(type.rawValue) named \"\(target)\". Names must match exactly; see 'timeliner \(type.rawValue) list'.")
        default:
            let ids = matches.map { entries[$0].0.uuidString }.joined(separator: ", ")
            throw AutomationError("\(matches.count) \(type.rawValue)s are named \"\(target)\". Use an id: \(ids).")
        }
    }

    private func required(_ value: String?, _ field: String) throws -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AutomationError("\"\(field)\" is required and can't be empty.")
        }
        return value
    }

    static func parseDate(_ text: String) throws -> FlexibleDate {
        let problem = AutomationError("\"\(text)\" is not a valid date. Use 2026, 2026-02, 2026-02-13 or 2026-02-13T14:30.")
        // FlexibleDate's own parser drops a leading minus sign and allows February 31.
        guard text.wholeMatch(of: /\d{1,4}(-\d{1,2}(-\d{1,2}(T\d{1,2}:\d{2})?)?)?/) != nil,
              let date = FlexibleDate(isoString: text), date.year > 0 else { throw problem }
        let parts = text.prefix { $0 != "T" }.split(separator: "-").compactMap { Int($0) }
        if parts.count == 3 {
            let month = FlexibleDate(year: parts[0], month: parts[1]).asDate
            guard let days = Calendar(identifier: .gregorian).range(of: .day, in: .month, for: month),
                  days.contains(parts[2]) else { throw problem }
        }
        return date
    }

    private static func checkOrder(_ start: FlexibleDate, _ end: FlexibleDate) throws {
        guard end.asDate >= start.asDate else {
            throw AutomationError("The end (\(end.isoString)) is before the start (\(start.isoString)).")
        }
    }

    private static func parseColor(_ text: String) throws -> String {
        guard text.wholeMatch(of: /#?[0-9A-Fa-f]{6}/) != nil else {
            throw AutomationError("\"\(text)\" is not a valid color. Use a hex color such as #3498DB.")
        }
        return "#" + text.suffix(6).uppercased()
    }
}
