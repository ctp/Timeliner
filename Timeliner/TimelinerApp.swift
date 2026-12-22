//
//  TimelinerApp.swift
//  Timeliner
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

@main
struct TimelinerApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: TimelinerAppDelegate

    var body: some Scene {
        DocumentGroup(editing: TimelinerSchema.models, contentType: .timelinerDocument) {
            ContentView()
        }
        .commands {
            TimelineCommands()
        }
    }
}

class TimelinerAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        removeShareMenu()
        AutomationServer.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AutomationServer.shared.stop()
    }

    private func removeShareMenu() {
        guard let fileMenu = NSApp.mainMenu?.item(withTitle: "File")?.submenu else { return }

        // Remove the Share item and any separator immediately following it.
        var indexToRemove: Int? = nil
        for (i, item) in fileMenu.items.enumerated() {
            if item.submenu?.title == "Share" || item.title == "Share" {
                indexToRemove = i
                break
            }
        }
        guard let idx = indexToRemove else { return }
        fileMenu.removeItem(at: idx)

        // Remove the separator that was directly after the Share item (now at the same index).
        if idx < fileMenu.items.count, fileMenu.items[idx].isSeparatorItem {
            fileMenu.removeItem(at: idx)
        }
    }
}

struct TimelineCommands: Commands {
    @FocusedBinding(\.fitToContent) private var fitToContent
    @FocusedBinding(\.showPointLabels) private var showPointLabels
    @FocusedBinding(\.showInspector) private var showInspector
    @FocusedBinding(\.exportPDF) private var exportPDF
    @FocusedBinding(\.exportPNG) private var exportPNG
    @FocusedBinding(\.showTodayLine) private var showTodayLine

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Install Command Line Tool\u{2026}") {
                CommandLineToolInstaller.install()
            }
        }

        // Timeliner has no help book, so the standard item would only show an error.
        CommandGroup(replacing: .help) {
            Button("Using Timeliner from the Command Line") {
                CommandLineHelp.show()
            }
        }

        CommandGroup(after: .saveItem) {
            Menu("Export") {
                Button("Export as PDF\u{2026}") {
                    exportPDF = true
                }
                .disabled(exportPDF == nil)

                Button("Export as PNG\u{2026}") {
                    exportPNG = true
                }
                .disabled(exportPNG == nil)
            }
        }

CommandGroup(after: .toolbar) {
            Button("Fit to Content") {
                fitToContent = true
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(fitToContent == nil)

            Toggle("Show Point Labels", isOn: Binding(
                get: { showPointLabels ?? false },
                set: { showPointLabels = $0 }
            ))
            .keyboardShortcut("l", modifiers: .command)
            .disabled(showPointLabels == nil)

            Toggle("Show Inspector", isOn: Binding(
                get: { showInspector ?? false },
                set: { showInspector = $0 }
            ))
            .keyboardShortcut("i", modifiers: .command)
            .disabled(showInspector == nil)

            Toggle("Show Today Line", isOn: Binding(
                get: { showTodayLine ?? true },
                set: { showTodayLine = $0 }
            ))
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(showTodayLine == nil)
        }
    }
}

extension UTType {
    static var timelinerDocument: UTType {
        UTType(importedAs: "com.timeliner.document")
    }
}
