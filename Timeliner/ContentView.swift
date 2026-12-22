//
//  ContentView.swift
//  Timeliner
//

import SwiftUI
import SwiftData

struct FitToContentKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

struct ShowPointLabelsKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

struct ShowInspectorKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

struct ExportPDFKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

struct ExportPNGKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

struct ShowTodayLineKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

extension FocusedValues {
    var fitToContent: Binding<Bool>? {
        get { self[FitToContentKey.self] }
        set { self[FitToContentKey.self] = newValue }
    }

    var showPointLabels: Binding<Bool>? {
        get { self[ShowPointLabelsKey.self] }
        set { self[ShowPointLabelsKey.self] = newValue }
    }

    var showInspector: Binding<Bool>? {
        get { self[ShowInspectorKey.self] }
        set { self[ShowInspectorKey.self] = newValue }
    }

    var exportPDF: Binding<Bool>? {
        get { self[ExportPDFKey.self] }
        set { self[ExportPDFKey.self] = newValue }
    }

    var exportPNG: Binding<Bool>? {
        get { self[ExportPNGKey.self] }
        set { self[ExportPNGKey.self] = newValue }
    }

    var showTodayLine: Binding<Bool>? {
        get { self[ShowTodayLineKey.self] }
        set { self[ShowTodayLineKey.self] = newValue }
    }
}

enum SidebarSelection: Hashable {
    case lane(UUID)
    case era(UUID)
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.undoManager) private var undoManager
    @Environment(\.colorScheme) private var colorScheme
    @Query(sort: \Lane.sortOrder) private var lanes: [Lane]
    @Query private var allEvents: [TimelineEvent]
    @Query(sort: \Era.sortOrder) private var eras: [Era]

    @State private var fitToContent = false
    @State private var showPointLabels = false
    @State private var showInspector = false
    @State private var exportPDF = false
    @State private var exportPNG = false
    @State private var showTodayLine = true
    @State private var canvasWidth: CGFloat = 800
    @State private var viewport = TimelineViewport(centerDate: Date(), scale: 86400 * 30, viewportWidth: 800)
    @State private var registryID: UUID?
    @State private var sidebarSelection: SidebarSelection?

    var body: some View {
        NavigationSplitView {
            List(selection: $sidebarSelection) {
                LaneListView()
                EraListView()
            }
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 180, ideal: 220)
            #endif
        } detail: {
            TimelineCanvasView(fitToContent: $fitToContent, showPointLabels: $showPointLabels, showInspector: $showInspector, showTodayLine: $showTodayLine, canvasWidth: $canvasWidth, viewport: $viewport, sidebarSelection: $sidebarSelection)
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: { showInspector.toggle() }) {
                    Label("Inspector", systemImage: showInspector ? "info.circle.fill" : "info.circle")
                }
            }
            ToolbarItem(placement: .automatic) {
                Button(action: { showPointLabels.toggle() }) {
                    Label("Show Point Labels", systemImage: showPointLabels ? "tag.fill" : "tag")
                }
            }
            ToolbarItem(placement: .automatic) {
                Button(action: { fitToContent = true }) {
                    Label("Fit to Content", systemImage: "arrow.left.and.line.vertical.and.arrow.right")
                }
            }
        }
        .focusedSceneValue(\.fitToContent, $fitToContent)
        .focusedSceneValue(\.showPointLabels, $showPointLabels)
        .focusedSceneValue(\.showInspector, $showInspector)
        .focusedSceneValue(\.exportPDF, $exportPDF)
        .focusedSceneValue(\.exportPNG, $exportPNG)
        .focusedSceneValue(\.showTodayLine, $showTodayLine)
        .onChange(of: exportPDF) { _, triggered in
            guard triggered else { return }
            exportPDF = false
            let documentTitle = NSDocumentController.shared.documents.first {
                $0.undoManager === undoManager
            }?.displayName ?? ""
            TimelineExporter.exportPDF(
                events: allEvents,
                lanes: lanes,
                eras: eras,
                colorScheme: colorScheme,
                viewport: viewport,
                documentTitle: documentTitle
            )
        }
        .onChange(of: exportPNG) { _, triggered in
            guard triggered else { return }
            exportPNG = false
            let documentTitle = NSDocumentController.shared.documents.first {
                $0.undoManager === undoManager
            }?.displayName ?? ""
            TimelineExporter.exportPNG(
                events: allEvents,
                lanes: lanes,
                eras: eras,
                colorScheme: colorScheme,
                viewport: viewport,
                documentTitle: documentTitle
            )
        }
        .onChange(of: sidebarSelection) { _, newValue in
            if newValue != nil { showInspector = true }
        }
        .onAppear {
            registerForAutomation()
        }
        .onChange(of: undoManager) {
            registerForAutomation()
        }
        .onChange(of: showTodayLine) { _, visible in
            if let id = registryID {
                DocumentRegistry.shared.setShowTodayLine(visible, for: id, notify: false)
            }
        }
        .onDisappear {
            if let id = registryID {
                DocumentRegistry.shared.unregister(id: id)
                registryID = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: DocumentRegistry.showTodayLineChangedNotification)) { note in
            guard let changedID = note.object as? UUID, changedID == registryID else { return }
            showTodayLine = DocumentRegistry.shared.showTodayLine(for: changedID)
        }
    }

    /// Registers this document so the command-line tool can edit it while it's open.
    private func registerForAutomation() {
        // SwiftUI shares the NSDocument's undo manager with its views.
        let document = undoManager.flatMap { manager in
            NSDocumentController.shared.documents.first { $0.undoManager === manager }
        }
        registryID = DocumentRegistry.shared.register(context: modelContext, document: document)
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [TimelineEvent.self, Lane.self, Era.self], inMemory: true)
}
