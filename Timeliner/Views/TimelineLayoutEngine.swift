//
//  TimelineLayoutEngine.swift
//  Timeliner
//

import SwiftUI

// MARK: - Shared Types

enum LabelPosition: Equatable {
    case none
    case above(tier: Int)
    case below(tier: Int)

    var isAbove: Bool {
        if case .above = self { return true }
        return false
    }

    var isBelow: Bool {
        if case .below = self { return true }
        return false
    }

    var tier: Int {
        switch self {
        case .none: return 0
        case .above(let t), .below(let t): return t
        }
    }

    static let tierHeight: CGFloat = 16
    static let connectorBase: CGFloat = 12
}

struct LineSegment {
    let from: CGPoint
    let to: CGPoint
}

struct ForkMerge {
    let x: CGFloat
    let row0Y: CGFloat
    let subRowY: CGFloat
    let isFork: Bool
}

struct ConnectionLines {
    let tracks: [LineSegment]
    let forkMerges: [ForkMerge]
}

// MARK: - Label Padding

struct LabelPadding {
    let top: CGFloat
    let bottom: CGFloat
}

func computeLabelPadding(positions: [UUID: LabelPosition]) -> LabelPadding {
    let maxAboveTier = positions.values.filter(\.isAbove).map(\.tier).max()
    let maxBelowTier = positions.values.filter(\.isBelow).map(\.tier).max()
    let top: CGFloat = maxAboveTier != nil
        ? LabelPosition.connectorBase + LabelPosition.tierHeight * CGFloat(maxAboveTier! + 1)
        : 0
    let bottom: CGFloat = maxBelowTier != nil
        ? LabelPosition.connectorBase + LabelPosition.tierHeight * CGFloat(maxBelowTier! + 1)
        : 0
    return LabelPadding(top: top, bottom: bottom)
}

func computeLaneRowHeight(
    events: [TimelineEvent],
    viewport: TimelineViewport,
    showPointLabels: Bool
) -> CGFloat {
    let layout = layoutEvents(events, viewport: viewport)
    let positions = showPointLabels
        ? computeLabelPositions(layout: layout, viewport: viewport).positions
        : [:]
    let padding = computeLabelPadding(positions: positions)
    let contentHeight = TimelineConstants.baseRowHeight * CGFloat(max(layout.totalRows, 1))
    return padding.top + contentHeight + padding.bottom
}

// MARK: - Layout Functions

func eventXRange(for event: TimelineEvent, viewport: TimelineViewport) -> (startX: CGFloat, endX: CGFloat) {
    let startX = viewport.xPosition(for: event.startDate.asDate)
    var endX: CGFloat
    if let end = event.endDate {
        endX = viewport.xPosition(for: end.asDate)
    } else {
        endX = startX + TimelineConstants.pointEventCollisionWidth
    }
    endX = max(endX, startX + TimelineConstants.minEventWidth)
    return (startX, endX)
}

func layoutEvents(_ events: [TimelineEvent], viewport: TimelineViewport) -> (layout: [(event: TimelineEvent, subRow: Int)], totalRows: Int) {
    let points = events.filter { $0.endDate == nil }.sorted { $0.startDate.asDate < $1.startDate.asDate }
    let spans = events.filter { $0.endDate != nil }.sorted { $0.startDate.asDate < $1.startDate.asDate }

    var assignments: [(event: TimelineEvent, subRow: Int)] = []
    var rowIntervals: [[(startX: CGFloat, endX: CGFloat)]] = [[]] // row 0 always exists

    func eventXInterval(_ event: TimelineEvent) -> (startX: CGFloat, endX: CGFloat) {
        let startX = viewport.xPosition(for: event.startDate.asDate)
        var endX: CGFloat
        if let end = event.endDate {
            endX = viewport.xPosition(for: end.asDate)
        } else {
            endX = startX + TimelineConstants.pointEventCollisionWidth
        }
        endX = max(endX, startX + TimelineConstants.minEventWidth)
        return (startX, endX)
    }

    func collides(_ interval: (startX: CGFloat, endX: CGFloat), inRow row: Int) -> Bool {
        for existing in rowIntervals[row] {
            if interval.startX < existing.endX && interval.endX > existing.startX {
                return true
            }
        }
        return false
    }

    // Point events always go in row 0
    for event in points {
        let interval = eventXInterval(event)
        assignments.append((event: event, subRow: 0))
        rowIntervals[0].append(interval)
    }

    // Spans use first-fit packing, checking actual collisions per row
    for event in spans {
        let interval = eventXInterval(event)
        var assigned = false
        for i in 0..<rowIntervals.count {
            if !collides(interval, inRow: i) {
                assignments.append((event: event, subRow: i))
                rowIntervals[i].append(interval)
                assigned = true
                break
            }
        }
        if !assigned {
            assignments.append((event: event, subRow: rowIntervals.count))
            rowIntervals.append([interval])
        }
    }

    return (layout: assignments, totalRows: max(rowIntervals.count, 1))
}

func computeLabelPositions(layout: (layout: [(event: TimelineEvent, subRow: Int)], totalRows: Int), viewport: TimelineViewport) -> (positions: [UUID: LabelPosition], offsets: [UUID: CGFloat]) {
    let points = layout.layout.filter { $0.event.isPointEvent }
        .sorted { $0.event.startDate.asDate < $1.event.startDate.asDate }

    guard !points.isEmpty else { return ([:], [:]) }

    var positions: [UUID: LabelPosition] = [:]
    let charWidth: CGFloat = 7
    let labelPadding: CGFloat = 8

    // Assign each label to the first free slot in an interleaved above/below sequence:
    // above(0), below(0), above(1), below(1), … growing both directions as needed.
    //
    // For each candidate slot we first try the label centred over its event (offset = 0).
    // If a higher-tier connector would pierce the label text, we try sliding the label
    // horizontally just enough to clear all piercing connectors — left or right, whichever
    // is smaller — then check that the shifted extent doesn't collide with other labels
    // already in that tier. If a valid shift exists we accept the slot with that offset;
    // only if no shift works do we reject the slot and try the next tier/side.
    //
    // The connector line is always drawn vertically at eventX regardless of offset, so
    // the label stays connected to its dot at all offsets.

    struct TierEntry {
        let labelStart: CGFloat   // after applying offset
        let labelEnd: CGFloat
        let eventX: CGFloat
        let offset: CGFloat
    }

    var aboveTiers: [[TierEntry]] = []
    var belowTiers: [[TierEntry]] = []

    func labelCollides(_ entries: [TierEntry], labelStart: CGFloat, labelEnd: CGFloat) -> Bool {
        entries.contains { labelStart < $0.labelEnd && labelEnd > $0.labelStart }
    }

    // Collect all higher-tier connector x-positions that fall inside [labelStart, labelEnd].
    func piercingConnectors(_ higherTiers: [[TierEntry]], labelStart: CGFloat, labelEnd: CGFloat) -> [CGFloat] {
        var xs: [CGFloat] = []
        for tier in higherTiers {
            for entry in tier where entry.eventX > labelStart && entry.eventX < labelEnd {
                xs.append(entry.eventX)
            }
        }
        return xs
    }

    // Given a label's unshifted [labelStart, labelEnd] and the set of piercing connector
    // x-positions, compute the smallest horizontal offset (left or right) that clears all
    // piercers, then verify it doesn't collide with existing same-tier labels.
    // Returns the offset if a valid placement exists, nil if the slot should be rejected.
    func bestOffset(
        labelStart: CGFloat, labelEnd: CGFloat, labelWidth: CGFloat,
        piercers: [CGFloat], sameTier: [TierEntry]
    ) -> CGFloat? {
        if piercers.isEmpty {
            // No connector-piercing issue; just check label-label collision at center.
            return labelCollides(sameTier, labelStart: labelStart, labelEnd: labelEnd) ? nil : 0
        }

        // Minimum gap to keep between a connector line and the label edge.
        let gap: CGFloat = 2

        // Shift right: move label so its left edge is past the rightmost piercer.
        let rightmostPiercer = piercers.max()!
        let rightShift = (rightmostPiercer + gap) - labelStart
        let rStart = labelStart + rightShift
        let rEnd   = labelEnd   + rightShift
        let rightOk = !labelCollides(sameTier, labelStart: rStart, labelEnd: rEnd)

        // Shift left: move label so its right edge is before the leftmost piercer.
        let leftmostPiercer = piercers.min()!
        let leftShift = labelEnd - (leftmostPiercer - gap)
        let lStart = labelStart - leftShift
        let lEnd   = labelEnd   - leftShift
        let leftOk = !labelCollides(sameTier, labelStart: lStart, labelEnd: lEnd)

        switch (rightOk, leftOk) {
        case (true, true):   return rightShift <= leftShift ? rightShift : -leftShift
        case (true, false):  return rightShift
        case (false, true):  return -leftShift
        case (false, false): return nil
        }
    }

    var offsets: [UUID: CGFloat] = [:]

    for item in points {
        let x = viewport.xPosition(for: item.event.startDate.asDate)
        let titleWidth = CGFloat(item.event.title.count) * charWidth
        let labelWidth = titleWidth + labelPadding
        let halfWidth  = labelWidth / 2
        let labelStart = x - halfWidth
        let labelEnd   = x + halfWidth

        var tier = 0
        while true {
            // ── Try above(tier) ──
            if tier == aboveTiers.count { aboveTiers.append([]) }
            let aboveHigher = Array(aboveTiers.dropFirst(tier + 1))
            let abovePiercers = piercingConnectors(aboveHigher, labelStart: labelStart, labelEnd: labelEnd)
            let sameTierAbove = aboveTiers[tier]
            if let offset = bestOffset(
                labelStart: labelStart, labelEnd: labelEnd, labelWidth: labelWidth,
                piercers: abovePiercers, sameTier: sameTierAbove
            ) {
                positions[item.event.id] = .above(tier: tier)
                offsets[item.event.id] = offset
                aboveTiers[tier].append(TierEntry(
                    labelStart: labelStart + offset, labelEnd: labelEnd + offset,
                    eventX: x, offset: offset
                ))
                break
            }

            // ── Try below(tier) ──
            if tier == belowTiers.count { belowTiers.append([]) }
            let belowHigher = Array(belowTiers.dropFirst(tier + 1))
            let belowPiercers = piercingConnectors(belowHigher, labelStart: labelStart, labelEnd: labelEnd)
            let sameTierBelow = belowTiers[tier]
            if let offset = bestOffset(
                labelStart: labelStart, labelEnd: labelEnd, labelWidth: labelWidth,
                piercers: belowPiercers, sameTier: sameTierBelow
            ) {
                positions[item.event.id] = .below(tier: tier)
                offsets[item.event.id] = offset
                belowTiers[tier].append(TierEntry(
                    labelStart: labelStart + offset, labelEnd: labelEnd + offset,
                    eventX: x, offset: offset
                ))
                break
            }

            tier += 1
        }
    }

    return (positions, offsets)
}

func computeConnectionLines(layout: [(event: TimelineEvent, subRow: Int)], viewport: TimelineViewport, baseRowHeight: CGFloat, yOffset: CGFloat = 0) -> ConnectionLines {
    guard !layout.isEmpty else { return ConnectionLines(tracks: [], forkMerges: []) }

    let sorted = layout.sorted { $0.event.startDate.asDate < $1.event.startDate.asDate }

    var subRowRanges: [Int: (minX: CGFloat, maxX: CGFloat)] = [:]
    for item in sorted {
        let range = eventXRange(for: item.event, viewport: viewport)
        if let existing = subRowRanges[item.subRow] {
            subRowRanges[item.subRow] = (
                minX: min(existing.minX, range.startX),
                maxX: max(existing.maxX, range.endX)
            )
        } else {
            subRowRanges[item.subRow] = (minX: range.startX, maxX: range.endX)
        }
    }

    var tracks: [LineSegment] = []
    for (subRow, range) in subRowRanges {
        let y = yOffset + baseRowHeight * CGFloat(subRow) + baseRowHeight / 2
        if subRow == 0 {
            tracks.append(LineSegment(from: CGPoint(x: 0, y: y),
                                      to: CGPoint(x: viewport.viewportWidth, y: y)))
        } else {
            tracks.append(LineSegment(from: CGPoint(x: range.minX, y: y),
                                      to: CGPoint(x: range.maxX, y: y)))
        }
    }

    let row0Y = yOffset + baseRowHeight / 2
    var forkMerges: [ForkMerge] = []
    for (subRow, range) in subRowRanges where subRow != 0 {
        let subRowY = yOffset + baseRowHeight * CGFloat(subRow) + baseRowHeight / 2
        forkMerges.append(ForkMerge(x: range.minX, row0Y: row0Y, subRowY: subRowY, isFork: true))
        forkMerges.append(ForkMerge(x: range.maxX, row0Y: row0Y, subRowY: subRowY, isFork: false))
    }

    return ConnectionLines(tracks: tracks, forkMerges: forkMerges)
}

// MARK: - Era Layout

/// Where one era is drawn in the era track. Row 0 is at the top.
struct EraPlacement {
    let era: Era
    let startX: CGFloat
    let endX: CGFloat
    let labelWidth: CGFloat
    var row = 0

    var width: CGFloat { endX - startX }
    /// Otherwise the label is drawn to the right of the era.
    var labelFitsInside: Bool { labelWidth + TimelineConstants.eraLabelGap <= width }
    /// Right edge of everything drawn, including a label outside the era.
    var occupiedEndX: CGFloat {
        labelFitsInside ? endX : endX + labelWidth + TimelineConstants.eraLabelGap * 2
    }
}

/// Stacks eras so that neither their lines nor their labels collide.
///
/// Rows fill from the bottom, longest era first, so shorter eras end up above longer ones.
/// An era is always above any longer era it overlaps in time. Between eras of the same
/// length, the lower `sortOrder`, then the earlier start, goes on top.
func layoutEras(_ eras: [Era], viewport: TimelineViewport) -> [EraPlacement] {
    // Measure the real text, not a per-character estimate.
    let font = NSFont.preferredFont(forTextStyle: .caption2)
    let longestFirst = eras
        .map { (era: $0, start: $0.startDate.asDate, end: $0.endDate.asDate) }
        .filter { $0.end > $0.start }
        .sorted { a, b in
            let (lengthA, lengthB) = (a.end.timeIntervalSince(a.start), b.end.timeIntervalSince(b.start))
            return (lengthA, a.era.sortOrder, a.start) > (lengthB, b.era.sortOrder, b.start)
        }

    var levels: [[(placement: EraPlacement, start: Date, end: Date)]] = [] // Bottom first
    for item in longestFirst {
        let placement = EraPlacement(
            era: item.era,
            startX: viewport.xPosition(for: item.start),
            endX: viewport.xPosition(for: item.end),
            labelWidth: ceil((item.era.name as NSString).size(withAttributes: [.font: font]).width)
        )
        let lowest = levels.lastIndex { level in
            level.contains { item.start < $0.end && item.end > $0.start }
        }.map { $0 + 1 } ?? 0
        let free = levels.indices.dropFirst(lowest).first { index in
            !levels[index].contains {
                placement.startX < $0.placement.occupiedEndX && placement.occupiedEndX > $0.placement.startX
            }
        }
        if let free {
            levels[free].append((placement, item.start, item.end))
        } else {
            levels.append([(placement, item.start, item.end)])
        }
    }

    return levels.reversed().enumerated().flatMap { row, level in
        level.map { entry in
            var placement = entry.placement
            placement.row = row
            return placement
        }
    }
}

/// Total height of the era track area for the given number of stacked collision rows.
func eraTrackHeight(numRows: Int) -> CGFloat {
    guard numRows > 0 else { return 0 }
    return TimelineConstants.eraTrackPadding * 2
        + TimelineConstants.eraTrackRowHeight * CGFloat(numRows)
}

// MARK: - ConnectionLinesShape

struct ConnectionLinesShape: Shape {
    let lines: ConnectionLines

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for segment in lines.tracks {
            path.move(to: segment.from)
            path.addLine(to: segment.to)
        }
        for fm in lines.forkMerges {
            let dy = abs(fm.subRowY - fm.row0Y)
            let spread = min(40, dy)
            if fm.isFork {
                path.move(to: CGPoint(x: fm.x - spread, y: fm.row0Y))
                path.addCurve(
                    to: CGPoint(x: fm.x, y: fm.subRowY),
                    control1: CGPoint(x: fm.x, y: fm.row0Y),
                    control2: CGPoint(x: fm.x - spread, y: fm.subRowY)
                )
            } else {
                path.move(to: CGPoint(x: fm.x, y: fm.subRowY))
                path.addCurve(
                    to: CGPoint(x: fm.x + spread, y: fm.row0Y),
                    control1: CGPoint(x: fm.x + spread, y: fm.subRowY),
                    control2: CGPoint(x: fm.x, y: fm.row0Y)
                )
            }
        }
        return path
    }
}
