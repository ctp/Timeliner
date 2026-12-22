//
//  CommandLineHelpTests.swift
//  TimelinerTests
//

import AppKit
import Testing
@testable import Timeliner

@MainActor
struct CommandLineHelpTests {
    @Test func usesFullPathUntilInstalled() {
        let path = "/Applications/My Apps/Timeliner.app/Contents/Helpers/timeliner"
        #expect(CommandLineHelp.command(installed: true, toolPath: path) == "timeliner")
        #expect(CommandLineHelp.command(installed: false, toolPath: path) == "'\(path)'")
        #expect(CommandLineHelp.command(installed: false, toolPath: "/A/timeliner") == "/A/timeliner")
        let instructions = CommandLineHelp.agentInstructions(command: "timeliner")
        #expect(instructions.contains("by running: timeliner --help\n"))
        #expect(instructions.contains("outside it"))
    }

    @Test func offersInstallOnlyWhenNeeded() {
        #expect(CommandLineHelp.makeAlert(installed: false, toolPath: "/A/timeliner").buttons.count == 3)
        #expect(CommandLineHelp.makeAlert(installed: true, toolPath: "/A/timeliner").buttons.count == 2)
    }

    @Test func detectsTemporaryLocation() {
        #expect(CommandLineToolInstaller.isTemporaryLocation(
            "/private/var/folders/x/T/AppTranslocation/1/d/Timeliner.app/Contents/Helpers/timeliner"))
        #expect(!CommandLineToolInstaller.isTemporaryLocation(
            "/Applications/Timeliner.app/Contents/Helpers/timeliner"))
    }

    @Test func toolIsEmbeddedAndMenuItemsExist() async throws {
        #expect(FileManager.default.isExecutableFile(atPath: CommandLineToolInstaller.tool.path))
        let titles = try #require(NSApp.mainMenu).items.flatMap { $0.submenu?.items.map(\.title) ?? [] }
        #expect(titles.contains("Using Timeliner from the Command Line"))
        #expect(titles.contains("Install Command Line Tool\u{2026}"))
        #expect(!titles.contains("Timeliner Help"))
        // Optional picture of the alert, for checking its layout by eye.
        if let file = ProcessInfo.processInfo.environment["ALERT_IMAGE"] {
            let alert = CommandLineHelp.makeAlert(installed: false, toolPath: CommandLineToolInstaller.tool.path)
            alert.window.appearance = NSAppearance(named: .aqua)
            alert.layout()
            alert.window.orderFront(nil)
            defer { alert.window.close() }
            try await Task.sleep(for: .milliseconds(500))
            let view = try #require(alert.window.contentView)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try #require(bitmap.representation(using: .png, properties: [:])).write(to: URL(filePath: file))
        }
    }
}
