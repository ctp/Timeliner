//
//  LaneListView.swift
//  Timeliner
//

import SwiftUI
import SwiftData

struct LaneListView: View {
    @Query(sort: \Lane.sortOrder) private var lanes: [Lane]

    var body: some View {
        Section("Lanes") {
            ForEach(lanes, id: \.id) { lane in
                HStack {
                    Circle()
                        .fill(Color(hex: lane.color) ?? .gray)
                        .frame(width: TimelineConstants.laneColorCircleSize, height: TimelineConstants.laneColorCircleSize)
                        .accessibilityHidden(true)
                    Text(lane.name)
                }
                .tag(SidebarSelection.lane(lane.id))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(lane.name)
                .accessibilityHint("Select to view details")
                .accessibilityAddTraits(.isButton)
            }
        }
    }
}

#Preview {
    LaneListView()
        .modelContainer(for: Lane.self, inMemory: true)
}
