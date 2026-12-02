import AppKit
import EffectSnapshotUI
import NotebookSync
import SwiftUI

@main
struct CheckSnapshot {
    @MainActor static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let views = try JSONDecoder().decode(TripWidgetViews.self, from: data)
        precondition(views.families.map(\.id) == [.systemSmall, .systemMedium])
        precondition(views.example.completed == 1)
        precondition(views.notStarted.accessibilityLabel.resolve([:]) == "No itinerary yet. Open Travel Notebook to start.")
        precondition(views.unreadable.accessibilityLabel.resolve([:]) == "Can’t read itinerary. Open Travel Notebook to check it.")

        func check(_ family: TripWidgetViews.Family, _ tasks: [TripSnapshot.Task], accessibility: Bool = false,
                   _ expected: String, _ fraction: CGFloat) {
            let snapshot = TripSnapshot(title: "Trip", tasks: tasks)
            guard let card = family.project(snapshot, accessibility: accessibility) else { fatalError("No card") }
            precondition(card.snapshot.accessibilityLabel.resolve(card.values) == "Trip. " + expected)
            precondition(card.percentages["progress"] == fraction)
        }
        let completed = TripSnapshot.Task(id: "0", title: "Omit me", done: true)
        let tasks = [completed] + ["{total}", "Café", "3", "4"].map { TripSnapshot.Task(id: $0, title: $0, done: false) }
        let small = views.families[0], medium = views.families[1]
        for family in [small, medium] {
            check(family, [], "Checklist: No stops planned.", 0)
            check(family, [completed], "Checklist: All stops ready. 1 of 1 done.", 1)
            check(family, tasks, accessibility: true, "Next stop: {total}. 1 of 5 done.", 0.2)
        }
        check(small, tasks, "Next stops: {total}; Café. 1 of 5 done.", 0.2)
        check(medium, tasks, "Next stops: {total}; Café; 3. 1 of 5 done.", 0.2)

        // Compare real rendered content rather than accepting a decoded but invisible Canvas.
        // Half and zero have the same visible task and tree; only the bound progress changes the dial.
        let pending = TripSnapshot.Task(id: "p", title: "Choose the train", done: false)
        for family in [small, medium] {
            let counts = try [[pending], [completed, pending], [completed]].enumerated().map { index, tasks in
                let card = family.project(TripSnapshot(title: "Trip", tasks: tasks), accessibility: false)!
                return try bluePixels(card, name: "\(family.id.rawValue)-\(index)", small: family.id == .systemSmall)
            }
            precondition(0 < counts[0] && counts[0] < counts[1] && counts[1] < counts[2], "Expected dotted, partial, then sealed dial: \(counts)")
        }
    }

    @MainActor private static func bluePixels(_ card: BoundSnapshot, name: String, small: Bool) throws -> Int {
        let content = ReadOnlySnapshotView(card).frame(width: small ? 130 : 290, height: 130)
            .background(.white).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.cgImage else { fatalError("Missing widget image") }
        let bitmap = NSBitmapImageRep(cgImage: image)
        if let directory = ProcessInfo.processInfo.environment["NEXT_STOP_IMAGE_DIR"] {
            let url = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try bitmap.representation(using: .png, properties: [:])!.write(to: url.appendingPathComponent(name + ".png"))
        }
        var count = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<(small ? 32 : 44) {
                guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.blueComponent - c.redComponent > 0.3 { count += 1 }
            }
        }
        return count
    }
}
