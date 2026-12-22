//
//  AutomationSocketTests.swift
//  TimelinerTests
//

import Darwin
import Foundation
import Testing
@testable import Timeliner

struct AutomationSocketTests {
    /// Runs with both ends open, so nothing but the message itself can end it.
    @Test(arguments: [2, 65_535, 65_536, 300_000])
    func messageEndsWithoutClosing(size: Int) async throws {
        var ends: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0)
        let (writer, reader) = (ends[0], ends[1])
        defer { close(writer); close(reader) }
        AutomationSocket.setTimeout(writer, seconds: 5)
        AutomationSocket.setTimeout(reader, seconds: 5)

        // The line break inside the text must not end the message early.
        let text = "a\nb" + String(repeating: "x", count: size)
        let message = try JSONEncoder().encode([text])
        DispatchQueue.global().async { try? AutomationSocket.writeMessage(writer, message) }
        let received = try AutomationSocket.readMessage(reader)
        #expect(try JSONDecoder().decode([String].self, from: received) == [text])
    }
}
