//
//  DocumentStore.swift
//  Shared by the app and the `timeliner` command-line tool.
//

import Foundation
import SwiftData

/// The models stored in a `.timeliner` document.
enum TimelinerSchema {
    static let models: [any PersistentModel.Type] = [TimelineEvent.self, Lane.self, Era.self]
}

/// Reads and edits one document through its ModelContext.
///
/// The app passes an open document's live context; the CLI passes a context on
/// a closed document's file. Neither saves here.
struct DocumentStore {
    let context: ModelContext

    func snapshot() throws -> DocumentSnapshot {
        var snapshot = DocumentSnapshot()
        snapshot.lanes = try context.fetch(FetchDescriptor<Lane>()).map {
            .init(id: $0.id, name: $0.name, color: $0.color, order: $0.sortOrder)
        }
        snapshot.events = try context.fetch(FetchDescriptor<TimelineEvent>()).map {
            .init(id: $0.id, title: $0.title, description: $0.eventDescription,
                  start: $0.startDate, end: $0.endDate, laneID: $0.lane?.id)
        }
        snapshot.eras = try context.fetch(FetchDescriptor<Era>()).map {
            .init(id: $0.id, name: $0.name, start: $0.startDate, end: $0.endDate, order: $0.sortOrder)
        }
        return snapshot
    }

    func contents() throws -> DocumentContents {
        try snapshot().contents
    }

    /// Applies all operations, or throws having changed nothing.
    func apply(_ operations: [Operation]) throws -> [Item] {
        var edited = try snapshot()
        let items = try edited.apply(operations)

        // Fetch everything before the first change so nothing can throw midway.
        var lanes = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Lane>()).map { ($0.id, $0) })
        let events = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<TimelineEvent>()).map { ($0.id, $0) })
        let eras = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Era>()).map { ($0.id, $0) })

        for record in edited.lanes where edited.touched.contains(record.id) {
            let lane: Lane
            if let existing = lanes[record.id] {
                lane = existing
            } else {
                lane = Lane(name: record.name, color: record.color, sortOrder: record.order)
                lane.id = record.id
                context.insert(lane)
                lanes[record.id] = lane
            }
            if lane.name != record.name { lane.name = record.name }
            if lane.color != record.color { lane.color = record.color }
            if lane.sortOrder != record.order { lane.sortOrder = record.order }
        }
        for record in edited.events where edited.touched.contains(record.id) {
            if let event = events[record.id] {
                if event.title != record.title { event.title = record.title }
                if event.eventDescription != record.description { event.eventDescription = record.description }
                if event.startDate != record.start { event.startDate = record.start }
                if event.endDate != record.end { event.endDate = record.end }
                if event.lane?.id != record.laneID { event.lane = record.laneID.flatMap { lanes[$0] } }
                event.modifiedAt = Date()
            } else {
                let event = TimelineEvent(title: record.title, eventDescription: record.description,
                                          startDate: record.start, endDate: record.end)
                event.id = record.id
                context.insert(event)
                event.lane = record.laneID.flatMap { lanes[$0] }
            }
        }
        for record in edited.eras where edited.touched.contains(record.id) {
            if let era = eras[record.id] {
                if era.name != record.name { era.name = record.name }
                if era.startDate != record.start { era.startDate = record.start }
                if era.endDate != record.end { era.endDate = record.end }
                if era.sortOrder != record.order { era.sortOrder = record.order }
            } else {
                let era = Era(name: record.name, startDate: record.start, endDate: record.end, sortOrder: record.order)
                era.id = record.id
                context.insert(era)
            }
        }
        for id in edited.deleted {
            if let event = events[id] { context.delete(event) }
            if let era = eras[id] { context.delete(era) }
            if let lane = lanes[id] { context.delete(lane) }
        }
        return items
    }
}
