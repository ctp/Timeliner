//
//  AppConnection.swift
//  Talks to running copies of Timeliner.
//

import AppKit
import Foundation

enum AppConnection {
    static let bundleIdentifier = "com.playswithfire.Timeliner"

    static func runningApps() throws -> [NSRunningApplication] {
        // A sandbox can hide running apps, which would look like none are running.
        try Sandbox.check()
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).filter { !$0.isTerminated }
    }

    /// Sends a request to each running copy and returns the first answer that isn't
    /// "not open". Returns nil if no copy has the document open.
    ///
    /// Throws if any running copy doesn't answer: it might have the document open,
    /// so treating it as closed could put two writers on one file.
    static func send(_ request: AutomationRequest) throws -> AutomationResponse? {
        for app in try runningApps() {
            guard let response = try send(request, to: app) else { continue }
            switch response.failure {
            case nil: return response
            case .notOpen: continue
            case .failed: throw AutomationError(response.message ?? "Timeliner couldn't do that.")
            }
        }
        return nil
    }

    static func openDocuments() throws -> [OpenDocument] {
        try runningApps().flatMap { try send(AutomationRequest(.list), to: $0)?.documents ?? [] }
    }

    /// Returns nil if the app quit in the meantime.
    private static func send(_ request: AutomationRequest, to app: NSRunningApplication) throws -> AutomationResponse? {
        let path = AutomationSocket.path(forProcess: app.processIdentifier)

        // An app that is still launching has no socket yet, so give it a moment.
        let deadline = (app.launchDate ?? .distantPast).addingTimeInterval(10)
        var connection: Int32?
        var failure = ""
        for attempt in 0... {
            if attempt > 0 {
                guard Date() < deadline else { break }
                Thread.sleep(forTimeInterval: 0.2)
            }
            if kill(app.processIdentifier, 0) != 0, errno == ESRCH { return nil }
            do { connection = try AutomationSocket.connect(to: path, timeout: 30); break } catch { failure = error.localizedDescription }
        }
        guard let connection else {
            if failure.hasSuffix(String(cString: strerror(EPERM))) { throw Sandbox.notPermitted("the running Timeliner app") }
            throw AutomationError("Timeliner is running but isn't accepting commands, so nothing was done. "
                + "It may be an older version; quit it and try again. (\(failure))")
        }
        defer { close(connection) }

        do {
            try AutomationSocket.writeMessage(connection, JSONEncoder().encode(request))
            shutdown(connection, SHUT_WR)
            return try JSONDecoder().decode(AutomationResponse.self, from: AutomationSocket.readMessage(connection))
        } catch {
            let changes = [.apply, .save, .setTodayLine].contains(request.command)
            throw AutomationError("Timeliner didn't answer (\(error.localizedDescription)). "
                + (changes ? "Check the document before retrying: the change may have been made." : "Try again."))
        }
    }

    /// Opens a document and waits until it can be edited.
    static func open(_ url: URL, background: Bool) throws -> OpenDocument {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            throw AutomationError("\(url.path(percentEncoded: false)) doesn't exist.")
        }
        guard let app = try runningApps().first?.bundleURL ?? enclosingApp
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            throw AutomationError("Can't find the Timeliner app. Move it to the Applications folder and open it once.")
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = !background
        nonisolated(unsafe) var result: Result<Void, any Error>?
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration) { _, error in
            let outcome: Result<Void, any Error> = error.map { .failure($0) } ?? .success(())
            DispatchQueue.main.async { result = outcome }
        }
        let deadline = Date(timeIntervalSinceNow: 20)
        while result == nil, Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        try result?.get()

        let request = AutomationRequest(.contents, document: url.path(percentEncoded: false))
        var lastError: (any Error)?
        while Date() < deadline {
            do {
                if let document = try send(request)?.documents?.first { return document }
            } catch {
                lastError = error
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw lastError ?? AutomationError("Timeliner didn't open \(url.path(percentEncoded: false)) in time.")
    }

    /// The app this tool is embedded in, following the /usr/local/bin link.
    private static var enclosingApp: URL? {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return app.pathExtension == "app" ? app : nil
    }
}
