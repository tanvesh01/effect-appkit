import EffectSnapshotUI
import Foundation
import NotebookSync
import WidgetKit

struct TripWidgetViews: Decodable {
    struct Family: Decodable {
        enum ID: String, Decodable {
            case systemSmall, systemMedium
            var family: WidgetFamily { self == .systemSmall ? .systemSmall : .systemMedium }
        }
        let id: ID
        let accessibilityLimit: Int
        let empty: ReadOnlySnapshot
        let upcoming: [ReadOnlySnapshot]

        func project(_ snapshot: TripSnapshot, accessibility: Bool) -> BoundSnapshot? {
            guard !upcoming.isEmpty, accessibilityLimit >= 0 else { return nil }
            let limit = min(upcoming.count - 1, accessibility ? accessibilityLimit : Int.max)
            let tasks = Array(snapshot.tasks.lazy.filter { !$0.done }.prefix(limit))
            let count = snapshot.tasks.count
            let completed = snapshot.completed
            var values = ["title": snapshot.title, "completed": String(completed), "total": String(count)]
            for (index, task) in tasks.enumerated() { values["task\(index)"] = task.title }
            return BoundSnapshot(count == 0 ? empty : upcoming[tasks.count], values: values,
                                 percentages: ["progress": count == 0 ? 0 : CGFloat(completed) / CGFloat(count)])
        }
    }

    let displayName, description: String
    let example: TripSnapshot
    let families: [Family]
    let notStarted, unreadable: ReadOnlySnapshot

    static let bundled: Self? = {
        do {
            guard let url = Bundle.main.url(forResource: "NextStopViews", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        } catch {
            NSLog("Next Stop: cannot load bundled view descriptions: %@", error.localizedDescription)
            return nil
        }
    }()
}
