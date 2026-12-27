//
//  EraLayoutTests.swift
//  TimelinerTests
//

import AppKit
import SwiftUI
import Testing
@testable import Timeliner

@MainActor
struct EraLayoutTests {
    private func era(_ name: String, _ start: String, _ end: String, order: Int = 0) throws -> Era {
        Era(name: name, startDate: try DocumentSnapshot.parseDate(start),
            endDate: try DocumentSnapshot.parseDate(end), sortOrder: order)
    }

    /// 2006 in the middle of a 1000-point window.
    private func viewport(years: Double) throws -> TimelineViewport {
        TimelineViewport(centerDate: try DocumentSnapshot.parseDate("2006-06-01").asDate,
                         scale: years * 365.25 * 86400 / 1000, viewportWidth: 1000)
    }

    private func rows(_ layout: [EraPlacement]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: layout.map { ($0.era.name, $0.row) })
    }

    private func collisions(_ layout: [EraPlacement]) -> [String] {
        layout.flatMap { a in
            layout.filter { b in
                a.era.id != b.era.id && a.row == b.row && a.startX <= b.startX && a.occupiedEndX > b.startX
            }.map { "\(a.era.name) / \($0.era.name)" }
        }
    }

    /// The eras of the document that showed the problem: back to back, with long names.
    private func spaceEras() throws -> [Era] {
        [try era("Late Soviet", "1986-02-19", "1991-12-26"),
         try era("Post-Soviet & Shuttle-Mir", "1991-12-26", "1998-11-20"),
         try era("ISS Assembly", "1998-11-20", "2011-07-21"),
         try era("Soyuz Monopoly", "2011-07-21", "2020-05-30"),
         try era("End of the Monopoly", "2020-05-30", "2022-02-24"),
         try era("After the Ukraine Invasion", "2022-02-24", "2026-12-24")]
    }

    @Test func labelsDoNotCollideAtAnyZoom() throws {
        for years in [1.0, 5, 20, 40, 57, 100, 300] {
            #expect(collisions(layoutEras(try spaceEras(), viewport: try viewport(years: years))) == [], "\(years) years")
        }
        let layout = rows(layoutEras(try spaceEras(), viewport: try viewport(years: 57)))
        #expect(try #require(layout["End of the Monopoly"]) < #require(layout["After the Ukraine Invasion"]))
        // Optional picture of the track, for checking it by eye.
        if let file = ProcessInfo.processInfo.environment["ERA_IMAGE"] {
            let view = EraTrackView(eras: try spaceEras(), viewport: try viewport(years: 57),
                                    selectedEraID: nil, onSelectEra: { _ in })
                .frame(width: 1000).background(.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            try #require(renderer.nsImage?.tiffRepresentation).write(to: URL(filePath: file))
        }
    }

    @Test func adjacentErasShareARowWhenLabelsFit() throws {
        let layout = layoutEras(try spaceEras(), viewport: try viewport(years: 5))
        #expect(Set(layout.map(\.row)) == [0])
    }

    @Test func shorterErasGoAboveLongerOnesTheyOverlap() throws {
        let eras = [try era("Long", "2000", "2012"), try era("Medium", "2008", "2014"), try era("Short", "2010", "2011"),
                    // Overlaps only Medium, so there's room in the bottom row, but it belongs above.
                    try era("Late", "2013", "2013-12-01")]
        let layout = layoutEras(eras, viewport: try viewport(years: 20))
        #expect(collisions(layout) == [])
        #expect(rows(layout) == ["Short": 0, "Late": 0, "Medium": 1, "Long": 2])
    }

    @Test func orderDecidesBetweenErasOfTheSameLength() throws {
        let eras = [try era("B", "2001-01-01", "2002-01-01", order: 2), try era("A", "2001-01-01", "2002-01-01", order: 1)]
        #expect(rows(layoutEras(eras, viewport: try viewport(years: 20))) == ["A": 0, "B": 1])
    }
}
