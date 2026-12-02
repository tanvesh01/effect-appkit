import EffectSnapshotUI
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
    func placeholder(in context: Context) -> StopEntry {
        StopEntry(date: .now, state: TripWidgetViews.bundled.map { .ready($0.example) } ?? .unreadable)
    }

    func getSnapshot(in context: Context, completion: @escaping (StopEntry) -> Void) {
        let current = currentEntry()
        let entry: StopEntry
        if context.isPreview, case .notStarted = current.state {
            entry = placeholder(in: context)
        } else {
            entry = current
        }
        #if DEBUG
        record(entry, in: context, callback: "snapshot")
        #endif
        completion(entry)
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
        #if DEBUG
        record(entry, in: context, callback: "timeline")
        #endif
        completion(Timeline(entries: [entry], policy: policy))
    }

    #if DEBUG
    private func record(_ entry: StopEntry, in context: Context, callback: String) {
        struct Observation: Encodable {
            let at: Double
            let callback, family, state: String
            let preview: Bool
            let revision, tasks, completed: Int?
        }
        let state: String
        var snapshot: TripSnapshot?
        switch entry.state {
        case .ready(let value): state = "ready"; snapshot = value
        case .notStarted: state = "notStarted"
        case .unreadable: state = "unreadable"
        }
        let report = Observation(at: entry.date.timeIntervalSince1970 * 1000, callback: callback,
                                 family: String(describing: context.family), state: state, preview: context.isPreview,
                                 revision: snapshot?.revision, tasks: snapshot?.tasks.count, completed: snapshot?.completed)
        do {
            let url = try TripStore.containerURL().appendingPathComponent("NextStop.devtools.json")
            try JSONEncoder().encode(report).write(to: url, options: .atomic)
        } catch {
            NSLog("Next Stop: cannot save WidgetKit diagnostics: %@", error.localizedDescription)
        }
    }
    #endif

    private func currentEntry() -> StopEntry {
        do {
            return try StopEntry(date: .now, state: TripStore.read().map(StopEntry.State.ready) ?? .notStarted)
        } catch {
            return StopEntry(date: .now, state: .unreadable)
        }
    }
}

private extension StopEntry {
    func project(family: WidgetFamily, accessibility: Bool) -> BoundSnapshot? {
        guard let views = TripWidgetViews.bundled else { return nil }
        switch state {
        case .ready(let snapshot):
            return views.families.first { $0.id.family == family }?.project(snapshot, accessibility: accessibility)
        case .notStarted: return BoundSnapshot(views.notStarted)
        case .unreadable: return BoundSnapshot(views.unreadable)
        }
    }
}

@main
struct NextStopWidget: Widget {
    var body: some WidgetConfiguration {
        let views = TripWidgetViews.bundled
        return StaticConfiguration(kind: TripStore.widgetKind, provider: StopProvider()) { entry in
            SnapshotWidgetView(tint: .blue, project: entry.project)
        }
        .configurationDisplayName(Text(verbatim: views?.displayName ?? TripStore.widgetKind))
        .description(Text(verbatim: views?.description ?? ""))
        .supportedFamilies(views?.families.map(\.id.family) ?? [.systemSmall])
    }
}
