//
//  AutomationServer.swift
//  Timeliner
//

import Darwin
import Foundation
import os

/// Accepts requests from the `timeliner` command-line tool.
nonisolated final class AutomationServer: Sendable {
    static let shared = AutomationServer()

    private let queue = DispatchQueue(label: "com.playswithfire.Timeliner.automation", attributes: .concurrent)
    private let log = Logger(subsystem: "com.playswithfire.Timeliner", category: "automation")

    func start() {
        removeStaleSockets()
        do {
            let listener = try AutomationSocket.listen(at: AutomationSocket.path(forProcess: getpid()))
            Thread.detachNewThread { [self] in
                while true {
                    let connection = accept(listener, nil, nil)
                    if connection >= 0 {
                        queue.async { self.serve(connection) }
                    } else if errno != EINTR && errno != ECONNABORTED {
                        log.error("accept failed: \(errno)")
                        Thread.sleep(forTimeInterval: 1)
                    }
                }
            }
        } catch {
            log.error("Command-line access is unavailable: \(error.localizedDescription)")
        }
    }

    func stop() {
        unlink(AutomationSocket.path(forProcess: getpid()))
    }

    private func serve(_ connection: Int32) {
        AutomationSocket.setTimeout(connection, seconds: 10)
        guard AutomationSocket.peerIsCurrentUser(connection) else {
            close(connection)
            return
        }
        let request: AutomationRequest
        do {
            request = try JSONDecoder().decode(AutomationRequest.self, from: AutomationSocket.readMessage(connection))
        } catch let error as AutomationError {
            reply(AutomationResponse(failure: .failed, message: "Timeliner couldn't read the request (\(error.message)). "
                + "Nothing was done; try again."), to: connection)
            return
        } catch {
            reply(AutomationResponse(failure: .failed, message: "Timeliner couldn't read the request. "
                + "The app and the command-line tool may be different versions."), to: connection)
            return
        }
        Task {
            let response = await CommandHandler.handle(request)
            queue.async { self.reply(response, to: connection) }
        }
    }

    private func reply(_ response: AutomationResponse, to connection: Int32) {
        defer { close(connection) }
        do {
            try AutomationSocket.writeMessage(connection, JSONEncoder().encode(response))
        } catch {
            log.error("Reply failed: \(error.localizedDescription)")
        }
    }

    /// Removes sockets left by copies of the app that crashed.
    private func removeStaleSockets() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: AutomationSocket.directory, includingPropertiesForKeys: nil)) ?? []
        for file in files {
            guard let match = file.lastPathComponent.wholeMatch(of: /automation-(\d+)\.sock/),
                  let pid = pid_t(match.1), kill(pid, 0) != 0, errno == ESRCH else { continue }
            unlink(file.path(percentEncoded: false))
        }
    }
}
