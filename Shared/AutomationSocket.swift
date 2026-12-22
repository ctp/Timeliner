//
//  AutomationSocket.swift
//  Shared by the app and the `timeliner` command-line tool.
//

import Darwin
import Foundation

/// Unix-socket plumbing. Each connection carries one JSON request and one JSON
/// response, each ended by a newline. JSONEncoder never puts one inside a message.
///
/// Don't rely on the other side closing to end a message: macOS occasionally fails
/// to wake a waiting read for that, so it would time out with the whole message in hand.
nonisolated enum AutomationSocket {
    static let maxMessageSize = 64 * 1024 * 1024

    static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "Timeliner", directoryHint: .isDirectory)
    }

    /// Each app process has its own socket, so the CLI can tell exactly which
    /// running copies have answered.
    static func path(forProcess pid: pid_t) -> String {
        directory.appending(path: "automation-\(pid).sock").path(percentEncoded: false)
    }

    static func listen(at path: String) throws -> Int32 {
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let fd = try makeSocket()
        unlink(path)
        // Bind with no access for others, rather than fixing permissions afterwards.
        let oldMask = umask(0o177)
        let bound = withAddress(path) { bind(fd, $0, $1) }
        umask(oldMask)
        guard bound == 0, Darwin.listen(fd, 16) == 0 else { throw closing(fd, "Can't listen on \(path)") }
        return fd
    }

    static func connect(to path: String, timeout: Int) throws -> Int32 {
        let fd = try makeSocket()
        setTimeout(fd, seconds: timeout)
        guard withAddress(path, { Darwin.connect(fd, $0, $1) }) == 0 else { throw closing(fd, "Can't connect to \(path)") }
        return fd
    }

    static func setTimeout(_ fd: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, size)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &time, size)
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func peerIsCurrentUser(_ fd: Int32) -> Bool {
        var uid: uid_t = 0, gid: gid_t = 0
        return getpeereid(fd, &uid, &gid) == 0 && uid == geteuid()
    }

    static func readMessage(_ fd: Int32) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count == 0 { return data }
            if count < 0 {
                if errno == EINTR { continue }
                throw AutomationError(errno == EAGAIN ? "timed out" : String(cString: strerror(errno)))
            }
            data.append(contentsOf: buffer[0..<count])
            if data.last == UInt8(ascii: "\n") { return data }
            guard data.count <= maxMessageSize else { throw AutomationError("message too large") }
        }
    }

    static func writeMessage(_ fd: Int32, _ data: Data) throws {
        try (data + [UInt8(ascii: "\n")]).withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = write(fd, bytes.baseAddress! + offset, bytes.count - offset)
                if count < 0 {
                    if errno == EINTR { continue }
                    throw AutomationError(errno == EAGAIN ? "timed out" : String(cString: strerror(errno)))
                }
                offset += count
            }
        }
    }

    private static func makeSocket() throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw AutomationError("Can't create a socket: \(String(cString: strerror(errno)))") }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        return fd
    }

    private static func closing(_ fd: Int32, _ message: String) -> AutomationError {
        let reason = String(cString: strerror(errno))
        close(fd)
        return AutomationError("\(message): \(reason)")
    }

    private static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else { errno = ENAMETOOLONG; return -1 }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
}
