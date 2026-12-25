//
//  Sandbox.swift
//  Recognizes a sandbox, such as an AI agent's, that keeps the tool from working.
//

import Foundation

enum Sandbox {
    private static let advice = "Run this command again outside the sandbox. "
        + "AI agents: ask the user to approve that first. If this app has no way to do that, "
        + "give the user the command to run in Terminal."

    /// The services needed to coordinate file access and to see running apps.
    private static let services = ["com.apple.FileCoordination", "com.apple.coreservices.launchservicesd"]

    /// Call before touching a document. Without these services, file access fails with
    /// a misleading error, and a running Timeliner looks as if it isn't running, which
    /// could put two writers on one file. Never work around this by skipping coordination.
    static func check() throws {
        for service in services {
            var port = mach_port_t(MACH_PORT_NULL)
            let result = bootstrap_look_up(bootstrap_port, service, &port)
            if result == KERN_SUCCESS { mach_port_deallocate(mach_task_self_, port) }
            if result == BOOTSTRAP_NOT_PRIVILEGED {
                throw AutomationError("A sandbox is blocking macOS services that timeliner needs, so nothing was done. "
                    + advice)
            }
        }
    }

    /// Ordinary file permissions fail with EACCES. EPERM means macOS itself refused,
    /// which is usually a sandbox but can also be a privacy setting or a locked file.
    static func notPermitted(_ path: String) -> AutomationError {
        AutomationError("macOS didn't permit access to \(path), so nothing was changed. "
            + "If this is running in a sandbox, that is probably why. " + advice)
    }

    /// Replaces an error caused by EPERM with one that says what to do.
    static func explaining<T>(_ path: String, _ body: () throws -> T) throws -> T {
        do { return try body() } catch {
            var cause: NSError? = error as NSError
            while let current = cause {
                if current.domain == NSPOSIXErrorDomain, current.code == Int(EPERM) { throw notPermitted(path) }
                cause = current.userInfo[NSUnderlyingErrorKey] as? NSError
            }
            throw error
        }
    }
}
