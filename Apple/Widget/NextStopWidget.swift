import NotebookSync
import SwiftUI
import WidgetKit

private struct StopEntry: TimelineEntry {
    enum State {
        case ready(TripSnapshot), notStarted, unreadable
    }

    let date: Date
    let state: State
}

private struct StopProvider: TimelineProvider {
    private static let example = TripSnapshot(title: "From Naples to the Alps", tasks: [
        .init(id: "levanto", title: "Book a room in Levanto", done: true),
        .init(id: "turin-train", title: "Choose the train to Turin", done: false),
        .init(id: "hut", title: "Reserve a bunk near Courmayeur", done: false)
    ])

    func placeholder(in context: Context) -> StopEntry {
        StopEntry(date: .now, state: .ready(Self.example))
    }

    func getSnapshot(in context: Context, completion: @escaping (StopEntry) -> Void) {
        let entry = currentEntry()
        if context.isPreview, case .notStarted = entry.state {
            completion(placeholder(in: context))
        } else {
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StopEntry>) -> Void) {
        let entry = currentEntry()
        // The app requests a reload after every save. Retry transient read failures independently.
        let policy: TimelineReloadPolicy
        if case .unreadable = entry.state {
            policy = .after(entry.date.addingTimeInterval(15 * 60))
        } else {
            policy = .never
        }
        completion(Timeline(entries: [entry], policy: policy))
    }

    private func currentEntry() -> StopEntry {
        do {
            return try StopEntry(date: .now, state: TripStore.read().map(StopEntry.State.ready) ?? .notStarted)
        } catch {
            return StopEntry(date: .now, state: .unreadable)
        }
    }
}

private struct StopView: View {
    let entry: StopEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Group {
            switch entry.state {
            case .ready(let snapshot):
                TripCard(snapshot: snapshot, widgetFamily: family)
            case .notStarted:
                notice("No itinerary yet", "Open Travel Notebook to start.", symbol: "map")
            case .unreadable:
                notice("Can’t read itinerary", "Open Travel Notebook to check it.", symbol: "exclamationmark.triangle")
            }
        }
        .tint(renderingMode == .fullColor ? Color.blue : Color.primary)
        .containerBackground(.background, for: .widget)
    }

    private func notice(_ title: String, _ message: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: symbol).foregroundStyle(.tint).widgetAccentable().accessibilityHidden(true)
            Text(verbatim: title).font(.headline)
            Text(verbatim: message).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

@main
struct NextStopWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TripStore.widgetKind, provider: StopProvider()) { entry in
            StopView(entry: entry)
        }
        .configurationDisplayName("Next Stop")
        .description("See upcoming items on your Travel Notebook checklist.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
