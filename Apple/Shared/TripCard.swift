import NotebookSync
import NotebookUI
import SwiftUI
import WidgetKit

struct TripCard: View {
    let snapshot: TripSnapshot
    var widgetFamily: WidgetFamily?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let compact = widgetFamily == .systemSmall
        let limit = widgetFamily == nil || typeSize.isAccessibilitySize ? 1 : (compact ? 2 : 3)
        let upcoming = Array(snapshot.tasks.lazy.filter { !$0.done }.prefix(limit))
        let status = upcoming.isEmpty ? "Checklist" : (upcoming.count == 1 ? "Next stop" : "Next stops")
        let emptyMessage = snapshot.tasks.isEmpty ? "No stops planned" : "All stops ready"
        let completed = snapshot.completed
        let count = snapshot.tasks.count
        let fraction = count == 0 ? 0 : CGFloat(completed) / CGFloat(count)
        let progress = "\(completed) of \(count) done"

        VStack(alignment: .leading, spacing: widgetFamily == nil ? 8 : 5) {
            NotebookTitle(compact ? status : snapshot.title, fraction: fraction,
                          font: compact ? .subheadline.bold() : (widgetFamily == nil ? .title2.bold() : .headline),
                          ringSize: compact ? 16 : 22)
                .widgetAccentable()
            if !compact {
                HStack {
                    Text(verbatim: status)
                    Spacer()
                    if count > 0 { Text(verbatim: progress).monospacedDigit() }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if upcoming.isEmpty {
                Text(verbatim: emptyMessage).font(.subheadline)
            } else {
                ForEach(upcoming) { task in
                    NotebookTaskLabel(task.title, done: task.done)
                        .font(widgetFamily == nil ? .body : (compact ? .caption : .subheadline))
                        .lineLimit(widgetFamily == nil ? nil : (compact ? 2 : 1))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: widgetFamily == nil ? nil : .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(snapshot.title). \(status): \(upcoming.isEmpty ? emptyMessage : upcoming.map(\.title).joined(separator: "; ")).\(count > 0 ? " \(progress)." : "")"))
    }
}
