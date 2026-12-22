//
//  ClosedDocument.swift
//  Direct access to a document that isn't open in the app.
//

import Foundation
import SQLite3
import SwiftData

struct ClosedDocument {
    private static let storeName = "StoreContent"
    let url: URL
    private var path: String { url.path(percentEncoded: false) }

    init(_ url: URL) { self.url = url }

    /// Reads from a temporary copy: opening a store can modify it, and reading must not.
    func contents() throws -> DocumentContents {
        try checkExists()
        return try Sandbox.explaining(path) { try withTemporaryDirectory { directory in
            let copy = directory.appending(path: "copy.timeliner")
            try coordinate(writing: false) { try FileManager.default.copyItem(at: $0, to: copy) }
            return try Self.withStore(in: copy) { try DocumentStore(context: $0).contents() }
        } }
    }

    func apply(_ operations: [Operation]) throws -> [Item] {
        try checkExists()
        guard access(url.appending(path: Self.storeName).path(percentEncoded: false), W_OK) == 0 else {
            if errno == EPERM { throw Sandbox.notPermitted(path) }
            throw AutomationError("\(path) is read-only.")
        }
        return try coordinate(writing: true) { url in
            // The app could have opened the document after the first check. It can't
            // finish opening it while this coordinated write is in progress.
            if try AppConnection.send(AutomationRequest(.contents, document: path)) != nil {
                throw AutomationError("\(path) was just opened in Timeliner. Nothing was changed; try again.")
            }
            let items = try Self.withStore(in: url) { context in
                let items = try DocumentStore(context: context).apply(operations)
                try context.save()
                return items
            }
            try Self.checkpoint(url)
            return items
        }
    }

    func create() throws {
        try Sandbox.check()
        guard url.pathExtension == "timeliner" else { throw AutomationError("The file name must end in .timeliner.") }
        guard !FileManager.default.fileExists(atPath: path) else { throw AutomationError("\(path) already exists.") }
        try Sandbox.explaining(path) { try withTemporaryDirectory { directory in
            let package = directory.appending(path: "new.timeliner")
            try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
            try Self.withStore(in: package) { try $0.save() }
            try Self.checkpoint(package)
            try coordinate(writing: true) { try FileManager.default.moveItem(at: package, to: $0) }
        } }
    }

    // MARK: - Helpers

    private func checkExists() throws {
        guard FileManager.default.fileExists(atPath: path) else { 
            throw AutomationError("\(path) doesn't exist. To create it, use 'timeliner doc new'.")
         }
        guard FileManager.default.fileExists(atPath: url.appending(path: Self.storeName).path(percentEncoded: false)) else {
            throw AutomationError("\(path) isn't a Timeliner document.")
        }
    }

    private static func withStore<T>(in package: URL, _ body: (ModelContext) throws -> T) throws -> T {
        // Release the container before returning so its database connection closes.
        try autoreleasepool {
            let configuration = ModelConfiguration(url: package.appending(path: storeName))
            let container = try ModelContainer(for: Schema(TimelinerSchema.models), configurations: configuration)
            let context = ModelContext(container)
            context.autosaveEnabled = false
            return try body(context)
        }
    }

    /// Moves everything from the write-ahead log into the main file, so the
    /// document is complete even if only that file is copied or synced.
    private static func checkpoint(_ package: URL) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        let file = package.appending(path: storeName).path(percentEncoded: false)
        // A new connection doesn't know the database has a log until it first reads,
        // and checkpointing before that reports success without doing anything.
        guard sqlite3_open_v2(file, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              sqlite3_busy_timeout(database, 5000) == SQLITE_OK,
              sqlite3_exec(database, "SELECT count(*) FROM sqlite_schema", nil, nil, nil) == SQLITE_OK,
              sqlite3_wal_checkpoint_v2(database, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil) == SQLITE_OK,
              logSize(of: file) == 0 else {
            throw AutomationError("The changes were saved, but the document's log couldn't be merged. "
                + "Keep the whole .timeliner package together when copying it.")
        }
    }

    private static func logSize(of file: String) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file + "-wal")
        return (attributes?[.size] as? Int) ?? 0
    }

    private func withTemporaryDirectory<T>(_ body: (URL) throws -> T) throws -> T {
        // On the destination's volume when creating, so the final move is atomic.
        let parent = url.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: parent.path(percentEncoded: false)) else {
            throw AutomationError("The folder \(parent.path(percentEncoded: false)) doesn't exist.")
        }
        let directory = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                    appropriateFor: parent, create: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        return try body(directory)
    }

    private func coordinate<T>(writing: Bool, _ body: (URL) throws -> T) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, any Error>?
        let coordinator = NSFileCoordinator()
        if writing {
            coordinator.coordinate(writingItemAt: url, options: [], error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw AutomationError("Couldn't get access to \(path).") }
        return try result.get()
    }
}
