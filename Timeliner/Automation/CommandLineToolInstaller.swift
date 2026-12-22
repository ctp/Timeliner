//
//  CommandLineToolInstaller.swift
//  Timeliner
//

import AppKit

/// Links the embedded `timeliner` tool into /usr/local/bin.
@MainActor
enum CommandLineToolInstaller {
    static let link = URL(filePath: "/usr/local/bin/timeliner")
    static var tool: URL { Bundle.main.bundleURL.appending(path: "Contents/Helpers/timeliner") }

    /// Whether `timeliner` in Terminal runs the tool in this copy of the app.
    static var isInstalled: Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path(percentEncoded: false)))
            == tool.path(percentEncoded: false)
    }

    static func quoted(_ path: String) -> String {
        path.wholeMatch(of: /[A-Za-z0-9_.\/-]+/) != nil ? path : "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// macOS runs a downloaded app from a temporary folder until it's moved.
    static func isTemporaryLocation(_ path: String) -> Bool {
        path.contains("/AppTranslocation/")
    }

    static func install() {
        if isTemporaryLocation(tool.path(percentEncoded: false)) {
            show("Move Timeliner to the Applications folder first.",
                 "macOS is running it from a temporary location, which the command line tool can't be linked to.")
            return
        }
        let toolPath = tool.path(percentEncoded: false)
        let linkPath = link.path(percentEncoded: false)
        let files = FileManager.default
        let currentTarget = try? files.destinationOfSymbolicLink(atPath: linkPath)

        if currentTarget == toolPath {
            show("The command line tool is already installed.", "Run “timeliner --help” in Terminal to get started.")
            return
        }
        if currentTarget == nil, files.fileExists(atPath: linkPath) {
            show("Something else is installed at \(linkPath).", "Move or rename that file, then try again.")
            return
        }
        do {
            if currentTarget != nil { try files.removeItem(at: link) }
            try files.createSymbolicLink(at: link, withDestinationURL: tool)
            show("The command line tool is installed.", "Run “timeliner --help” in Terminal to get started.")
        } catch {
            let command = "sudo mkdir -p /usr/local/bin && sudo ln -sfn \(quoted(toolPath)) \(linkPath)"
            let alert = NSAlert()
            alert.messageText = "Installing the command line tool needs administrator permission."
            alert.informativeText = "Run this command in Terminal:\n\n\(command)"
            alert.addButton(withTitle: "Copy Command")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
        }
    }

    private static func show(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }
}
