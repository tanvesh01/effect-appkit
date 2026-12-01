import Foundation

import NotebookSync

enum TripStore {
    static let widgetKind = "NextStop"

    private enum StoreError: LocalizedError {
        case missingGroupIdentifier, sharedContainerUnavailable

        var errorDescription: String? {
            switch self {
            case .missingGroupIdentifier: "Travel Notebook has no configured App Group."
            case .sharedContainerUnavailable: "The shared Travel Notebook folder is unavailable."
            }
        }
    }

    static func containerURL() throws -> URL {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "TripAppGroup") as? String,
              !group.isEmpty else { throw StoreError.missingGroupIdentifier }
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { throw StoreError.sharedContainerUnavailable }
        return folder
    }

    static func read() throws -> TripSnapshot? {
        let url = try containerURL().appendingPathComponent("trip.json")
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        return try JSONDecoder().decode(TripSnapshot.self, from: data)
    }

    static func write(_ snapshot: TripSnapshot) throws {
        try JSONEncoder().encode(snapshot).write(to: containerURL().appendingPathComponent("trip.json"), options: .atomic)
    }
}
