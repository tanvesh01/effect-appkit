import Foundation

struct BriefCommand: Encodable, Sendable {
    let op: String
    var question: String? = nil
    var requestId: String? = nil
    var name: String? = nil
    var url: String? = nil
    var tools: [String]? = nil
    var tokenEnv: String? = nil
}

/// A fresh child per command; stdout is drained before waiting so long briefs cannot fill the pipe.
func requestBrief(_ command: BriefCommand, backend: URL) async throws -> String {
    try await Task.detached(priority: .userInitiated) {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["node", backend.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        let request = try JSONEncoder().encode(command)
        try process.run()
        do {
            try input.fileHandleForWriting.write(contentsOf: request)
            try input.fileHandleForWriting.close()
            let response = try output.fileHandleForReading.readToEnd() ?? Data()
            process.waitUntilExit()
            guard process.terminationStatus == 0, !response.isEmpty,
                  let text = String(data: response, encoding: .utf8) else {
                throw NSError(domain: "WorkBrief", code: Int(process.terminationStatus), userInfo: [
                    NSLocalizedDescriptionKey: "The local backend did not return a response. Check that Node is available on PATH and try again."
                ])
            }
            return text
        } catch {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
            throw error
        }
    }.value
}
