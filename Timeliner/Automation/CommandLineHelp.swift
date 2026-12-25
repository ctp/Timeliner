//
//  CommandLineHelp.swift
//  Timeliner
//

import AppKit

/// Help > Using Timeliner from the Command Line.
@MainActor
enum CommandLineHelp {
    /// What to type to run the tool: its short name once installed, or its full path.
    static func command(installed: Bool, toolPath: String) -> String {
        installed ? "timeliner" : CommandLineToolInstaller.quoted(toolPath)
    }

    /// Everything an agent with no other context needs to get started.
    static func agentInstructions(command: String) -> String {
        "Use Timeliner's command-line tool to create and edit my timelines (.timeliner documents). "
            + "Before you start, read its instructions by running: \(command) --help\n\n"
            + "If you run commands in a sandbox, ask me to approve running this tool outside it. "
            + "It needs macOS services that sandboxes often block. If you can't do that, "
            + "give me the commands to run in Terminal."
    }

    static func makeAlert(installed: Bool, toolPath: String) -> NSAlert {
        let command = command(installed: installed, toolPath: toolPath)
        let alert = NSAlert()
        alert.messageText = "Using Timeliner from the Command Line"
        alert.informativeText = """
            Timeliner includes a tool for creating and editing timelines from Terminal, \
            or with an AI agent such as Claude Code or Codex. To see how it works, run:

            \(command) --help

            To have an AI agent build a timeline for you, click Copy Instructions for Agent, \
            then paste them to the agent along with what you'd like.
            """
        alert.addButton(withTitle: "Copy Instructions for Agent")
        alert.addButton(withTitle: "Done")
        if !installed { alert.addButton(withTitle: "Install Command Line Tool\u{2026}") }
        return alert
    }

    static func show() {
        let toolPath = CommandLineToolInstaller.tool.path(percentEncoded: false)
        if CommandLineToolInstaller.isTemporaryLocation(toolPath) {
            // The path would stop working, so don't hand it out.
            CommandLineToolInstaller.install()
            return
        }
        let installed = CommandLineToolInstaller.isInstalled
        switch makeAlert(installed: installed, toolPath: toolPath).runModal() {
        case .alertFirstButtonReturn:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(
                agentInstructions(command: command(installed: installed, toolPath: toolPath)), forType: .string)
        case .alertThirdButtonReturn:
            CommandLineToolInstaller.install()
        default:
            break
        }
    }
}
