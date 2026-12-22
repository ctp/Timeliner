//
//  EventView.swift
//  Timeliner
//

import SwiftUI

struct EventView: View {
    let event: TimelineEvent
    let viewport: TimelineViewport
    let isSelected: Bool
    let onSelect: () -> Void
    var subRow: Int = 0
    var rowHeight: CGFloat = 40
    var labelPosition: LabelPosition = .none
    var labelXOffset: CGFloat = 0
    var yOffset: CGFloat = 0

    private let eventHeight: CGFloat = TimelineConstants.eventHeight
    private let baseRowHeight: CGFloat = TimelineConstants.baseRowHeight

    private var yCenter: CGFloat {
        yOffset + baseRowHeight * CGFloat(subRow) + baseRowHeight / 2
    }

    var body: some View {
        if event.isPointEvent {
            pointEventView
        } else {
            spanEventView
        }
    }

    private func eventInteractions<V: View>(_ content: V) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                onSelect()
            }
            .help(event.title)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(accessibilityValue)
            .accessibilityHint("Select to view details")
            .accessibilityAddTraits(.isButton)
    }

    private var accessibilityLabel: String {
        let typeName = event.isPointEvent ? "Point event" : "Span event"
        return "\(typeName): \(event.title)"
    }

    private var accessibilityValue: String {
        if let end = event.endDate {
            return "\(event.startDate.isoString) to \(end.isoString)"
        }
        return event.startDate.isoString
    }

    private var pointEventView: some View {
        let x = viewport.xPosition(for: event.startDate.asDate)
        let isAbove = labelPosition.isAbove
        let showLabel = labelPosition != .none
        let tier = CGFloat(labelPosition.tier)
        let connectorLength = LabelPosition.connectorBase + LabelPosition.tierHeight * tier

        return ZStack {
            eventInteractions(
                ZStack {
                    Circle()
                        .fill(Color(nsColor: .textBackgroundColor))
                        .frame(width: TimelineConstants.pointEventDotSize, height: TimelineConstants.pointEventDotSize)
                    Circle()
                        .fill(eventColor.opacity(0.1))
                        .strokeBorder(eventColor, lineWidth: 2)
                        .frame(width: TimelineConstants.pointEventDotSize, height: TimelineConstants.pointEventDotSize)

                    if isSelected {
                        Circle()
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                            .frame(width: 16, height: 16)
                    }
                }
            )
            .position(x: x, y: yCenter)

            if showLabel {
                let dotEdge = yCenter + (isAbove ? -6 : 6)
                let lineEnd = dotEdge + (isAbove ? -connectorLength : connectorLength)
                let textY = lineEnd + (isAbove ? -6 : 6)
                let labelX = x + labelXOffset

                // Connector line
                Path { path in
                    path.move(to: CGPoint(x: x, y: dotEdge))
                    path.addLine(to: CGPoint(x: x, y: lineEnd))
                }
                .stroke(eventColor.opacity(0.5), lineWidth: 1)

                // Label text
                Text(event.title)
                    .font(.caption2)
                    .foregroundColor(eventColor)
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: labelX, y: textY)
            }
        }
    }

    private var spanEventView: some View {
        let startX = viewport.xPosition(for: event.startDate.asDate)
        let endX = event.endDate.map { viewport.xPosition(for: $0.asDate) } ?? startX
        let width = max(endX - startX, TimelineConstants.minEventWidth)

        return eventInteractions(
            RoundedRectangle(cornerRadius: TimelineConstants.spanCornerRadius)
                .fill(Color(nsColor: .textBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: TimelineConstants.spanCornerRadius)
                        .fill(eventColor.opacity(0.1))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: TimelineConstants.spanCornerRadius)
                        .strokeBorder(isSelected ? Color.accentColor : eventColor, lineWidth: 2)
                )
                .overlay(
                    Text(event.title)
                        .font(.caption)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .foregroundColor(eventColor),
                    alignment: .leading
                )
                .frame(width: width, height: eventHeight)
        )
        .position(x: startX + width / 2, y: yCenter)
    }

    private var eventColor: Color {
        if let lane = event.lane, let hex = Color(hex: lane.color) {
            return hex
        }
        return .blue
    }
}

#Preview {
    let event = TimelineEvent(
        title: "Test Event",
        startDate: FlexibleDate(year: 2024, month: 6, day: 15)
    )
    return EventView(
        event: event,
        viewport: TimelineViewport(centerDate: Date(), scale: 86400, viewportWidth: 400),
        isSelected: false,
        onSelect: {}
    )
    .frame(width: 400, height: 50)
}
