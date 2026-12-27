//
//  EraTrackView.swift
//  Timeliner
//

import SwiftUI
import AppKit

/// A compact header strip showing eras as labeled bracket-style markers,
/// placed between the time axis and the lane scroll area.
///
/// Eras whose lines or labels would collide are stacked into separate rows,
/// shorter eras above longer ones (see `layoutEras`).
struct EraTrackView: View {
    let eras: [Era]
    let viewport: TimelineViewport
    let selectedEraID: UUID?
    let onSelectEra: (Era) -> Void

    var body: some View {
        let layout = layoutEras(eras, viewport: viewport)
        let numRows = (layout.map(\.row).max() ?? -1) + 1
        let trackHeight = eraTrackHeight(numRows: numRows)

        ZStack(alignment: .topLeading) {
            // Lines and caps — drawn via Canvas for crisp, lightweight rendering.
            // When the label fits inside the era, the line is split into two segments
            // with a gap sized to the actual measured text width.
            Canvas { context, _ in
                for entry in layout {
                    let (startX, endX, width) = (entry.startX, entry.endX, entry.width)

                    let rowTop = TimelineConstants.eraTrackPadding
                        + CGFloat(entry.row) * TimelineConstants.eraTrackRowHeight
                    let lineY = rowTop + TimelineConstants.eraTrackRowHeight / 2
                    let capHalf = TimelineConstants.eraCapHeight / 2
                    let isSelected = entry.era.id == selectedEraID
                    let color = Color.accentColor.opacity(isSelected ? 1.0 : 0.65)

                    if entry.labelFitsInside {
                        let labelCenter = startX + width / 2
                        let gapHalf = entry.labelWidth / 2 + 2  // 2pt clearance each side
                        let gapStart = labelCenter - gapHalf
                        let gapEnd   = labelCenter + gapHalf
                        if gapStart > startX {
                            var seg = Path()
                            seg.move(to: CGPoint(x: startX, y: lineY))
                            seg.addLine(to: CGPoint(x: gapStart, y: lineY))
                            context.stroke(seg, with: .color(color),
                                           lineWidth: TimelineConstants.eraLineThickness)
                        }
                        if gapEnd < endX {
                            var seg = Path()
                            seg.move(to: CGPoint(x: gapEnd, y: lineY))
                            seg.addLine(to: CGPoint(x: endX, y: lineY))
                            context.stroke(seg, with: .color(color),
                                           lineWidth: TimelineConstants.eraLineThickness)
                        }
                    } else {
                        var line = Path()
                        line.move(to: CGPoint(x: startX, y: lineY))
                        line.addLine(to: CGPoint(x: endX, y: lineY))
                        context.stroke(line, with: .color(color),
                                       lineWidth: TimelineConstants.eraLineThickness)
                    }

                    var startCap = Path()
                    startCap.move(to: CGPoint(x: startX, y: lineY - capHalf))
                    startCap.addLine(to: CGPoint(x: startX, y: lineY + capHalf))
                    context.stroke(startCap, with: .color(color),
                                   lineWidth: TimelineConstants.eraLineThickness)

                    var endCap = Path()
                    endCap.move(to: CGPoint(x: endX, y: lineY - capHalf))
                    endCap.addLine(to: CGPoint(x: endX, y: lineY + capHalf))
                    context.stroke(endCap, with: .color(color),
                                   lineWidth: TimelineConstants.eraLineThickness)
                }
            }

            // Labels and tap targets as SwiftUI views
            ForEach(layout, id: \.era.id) { entry in
                let era = entry.era
                let rowTop = TimelineConstants.eraTrackPadding
                    + CGFloat(entry.row) * TimelineConstants.eraTrackRowHeight
                let centerY = rowTop + TimelineConstants.eraTrackRowHeight / 2
                let color = Color.accentColor.opacity(era.id == selectedEraID ? 1.0 : 0.65)

                if entry.labelFitsInside {
                    Text(era.name)
                        .font(.caption2)
                        .foregroundColor(color)
                        .lineLimit(1)
                        .position(x: entry.startX + entry.width / 2, y: centerY)
                        .allowsHitTesting(false)
                } else {
                    // Label overflows: left-align starting just right of the end cap.
                    let labelX = entry.endX + TimelineConstants.eraLabelGap
                    let rightWidth = max(0, viewport.viewportWidth - labelX)
                    Text(era.name)
                        .font(.caption2)
                        .foregroundColor(color)
                        .lineLimit(1)
                        .frame(maxWidth: rightWidth, alignment: .leading)
                        .position(x: labelX + rightWidth / 2, y: centerY)
                        .allowsHitTesting(false)
                }

                // Transparent full-row tap target
                Color.clear
                    .frame(width: max(entry.width, 8),
                           height: TimelineConstants.eraTrackRowHeight)
                    .position(x: entry.startX + max(entry.width, 8) / 2, y: centerY)
                    .contentShape(Rectangle())
                    .onTapGesture { onSelectEra(era) }
            }
        }
        .frame(height: trackHeight)
    }
}
