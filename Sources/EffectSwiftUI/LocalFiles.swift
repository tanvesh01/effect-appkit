import SwiftUI
import UniformTypeIdentifiers

// Read metadata during the user's grant. No file contents, bookmark, or persistent grant crosses the bridge.
func localFileReference(_ url: URL) -> [String: String]? {
    guard url.isFileURL, (url.host ?? "").isEmpty || url.host == "localhost" else { return nil }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
    return ["name": url.lastPathComponent, "url": url.absoluteString]
}

struct NodeFileImporter: View {
    let node: NativeNode
    @State private var presented = false

    var body: some View {
        Button(node.text) { presented = true }
            .fileImporter(isPresented: $presented, allowedContentTypes: [.data]) { result in
                if case let .success(url) = result { node.selectFile(url) }
            }
    }
}

// Request the file URL representation, not arbitrary text, network URLs, or a temporary copy of the contents.
struct DroppedFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .fileURL) { data in
            guard let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { throw URLError(.badURL) }
            return Self(url: url)
        }
    }
}
