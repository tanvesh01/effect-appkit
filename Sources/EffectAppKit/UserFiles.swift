import AppKit
import Darwin

/// Grants are per surface. Keep an open descriptor, not a pathname that could be replaced later.
@MainActor
final class UserFileGrants {
    private final class Read {
        let emit: NativeAppService.Emit
        var bytes = DispatchData.empty
        init(_ emit: @escaping NativeAppService.Emit) { self.emit = emit }
    }
    private final class Grant {
        let channel: DispatchIO
        var pending: Read?
        init(_ channel: DispatchIO) { self.channel = channel }
    }
    private var grants: [String: Grant] = [:]
    private var panel: NSOpenPanel?
    private var closed = false

    func grant(_ url: URL) throws -> [String: String] {
        guard !closed, url.isFileURL else { throw NativeServiceError("No file access") }
        let scoped = url.startAccessingSecurityScopedResource()
        let fd = url.withUnsafeFileSystemRepresentation { $0.map { Darwin.open($0, O_RDONLY | O_CLOEXEC | O_NONBLOCK) } ?? -1 }
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            if fd >= 0 { Darwin.close(fd) }
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw NativeServiceError("Choose a readable regular file")
        }
        let channel = DispatchIO(type: .stream, fileDescriptor: fd, queue: .global()) { _ in
            Darwin.close(fd)
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let token = UUID().uuidString
        grants[token] = Grant(channel)
        return ["token": token, "name": url.lastPathComponent]
    }

    func pick(in window: NSWindow?, emit: @escaping NativeAppService.Emit) throws -> NativeAppService.Cancel {
        guard !closed, let window, panel == nil else { throw NativeServiceError("File picker unavailable") }
        let panel = NSOpenPanel()
        self.panel = panel
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { [weak self, weak panel] response in
            guard let self, let panel, self.panel === panel else { return }
            self.panel = nil
            do {
                if response == .OK, let url = panel.url { emit(.value(try self.grant(url))) }
                else { emit(.value(NSNull())) }
                emit(.end)
            } catch { emit(.failure(error.localizedDescription)) }
        }
        return { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel else { return }
            self.panel = nil
            panel.cancel(nil)
        }
    }

    // Demand-driven: a slow JS consumer cannot build up an unbounded native/JS queue.
    func next(_ token: String, emit: @escaping NativeAppService.Emit) throws -> NativeAppService.Cancel {
        guard let grant = grants[token] else { throw NativeServiceError("Unknown or released file grant") }
        guard grant.pending == nil else { throw NativeServiceError("A file read is already pending") }
        let read = Read(emit)
        grant.pending = read
        grant.channel.read(offset: 0, length: 64 * 1024, queue: .main) { [weak self, weak grant, weak read] done, data, error in
            MainActor.assumeIsolated {
                guard let self, let grant, let read, grant.pending === read else { return }
                if let data { read.bytes.append(data) }
                guard done || error != 0 else { return }
                grant.pending = nil
                if error != 0 {
                    self.release(token)
                    read.emit(.failure("Could not read selected file"))
                } else {
                    if read.bytes.isEmpty { self.release(token) }
                    read.emit(.value(Data(read.bytes).base64EncodedString()))
                    read.emit(.end)
                }
            }
        }
        return { [weak self, weak grant, weak read] in
            if let read, grant?.pending === read { self?.release(token) }
        }
    }

    func release(_ token: String) {
        guard let grant = grants.removeValue(forKey: token) else { return }
        let read = grant.pending
        grant.pending = nil
        grant.channel.close(flags: .stop)
        read?.emit(.failure("File grant released"))
    }

    func close() {
        closed = true
        let picker = panel
        panel = nil
        picker?.cancel(nil)
        while let token = grants.keys.first { release(token) }
    }
}

extension NativeAppService {
    /// Read-only, single-consumer file grants issued by an open panel or a Finder drop on this surface.
    /// The host supplies the owning sheet window, never a process-wide key window lookup.
    public static func userFiles(window: @escaping @MainActor () -> NSWindow?) -> NativeAppService {
        NativeAppService("userFiles") {
            let files = UserFileGrants()
            var endpoint = Endpoint(call: { method, input in
                guard method == "release", let token = input as? String else { throw NativeServiceError("Expected a file grant to release") }
                files.release(token)
                return NSNull()
            }, listen: { method, input, emit in
                if method == "pick" { return try files.pick(in: window(), emit: emit) }
                guard method == "next", let token = input as? String else { throw NativeServiceError("Expected a file grant to read") }
                return try files.next(token, emit: emit)
            }, close: { files.close() })
            endpoint.userFiles = files
            return endpoint
        }
    }
}
