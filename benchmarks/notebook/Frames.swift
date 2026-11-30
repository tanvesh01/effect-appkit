import CoreMedia
import CoreVideo
import Darwin
import Foundation
import ScreenCaptureKit

@available(macOS 14.0, *)
final class Frames: NSObject, SCStreamOutput, SCStreamDelegate {
    private let queue = DispatchQueue(label: "notebook.changed-frames", qos: .userInitiated)
    private let crop: CGRect
    private let numer: UInt64
    private let denom: UInt64
    private var capture: SCStream!
    // All mutable sampling state lives on queue; the IOSurface never escapes the callback.
    private var baseline: [UInt32] = []
    private var scratch: [UInt32] = []
    private var changes: [UInt64] = []
    private var baselineWaiter: CheckedContinuation<Void, Error>?
    private var streamFailure: Error?

    private init(crop: CGRect) {
        self.crop = crop
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        numer = UInt64(timebase.numer)
        denom = UInt64(timebase.denom)
        super.init()
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "NotebookFrames", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    static func start(pid: pid_t, windowTitle: String, crop: CGRect) async throws -> Frames {
        guard crop.size.width > 0, crop.size.height > 0,
              CGRect(x: 0, y: 0, width: 1, height: 1).contains(crop) else {
            throw error("Expected a positive normalized window crop, got \(crop)")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let matches = content.windows.filter {
            $0.owningApplication?.processID == pid && $0.title == windowTitle && $0.windowLayer == 0
        }
        guard matches.count == 1, let window = matches.first else {
            throw error("Expected one visible normal window named '\(windowTitle)' for PID \(pid); found \(matches.count)")
        }
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width.rounded())
        config.height = Int(window.frame.height.rounded())
        config.scalesToFit = true
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 5

        let result = Frames(crop: crop)
        let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: result)
        result.capture = stream
        try stream.addStreamOutput(result, type: .screen, sampleHandlerQueue: result.queue)
        do {
            try await stream.startCapture()
            try await result.awaitBaseline()
        } catch {
            try? await stream.stopCapture()
            try? stream.removeStreamOutput(result, type: .screen)
            throw error
        }
        return result
    }

    private func awaitBaseline() async throws {
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
            queue.async {
                if let error = self.streamFailure { waiter.resume(throwing: error); return }
                if !self.baseline.isEmpty { waiter.resume(); return }
                self.baselineWaiter = waiter
                self.queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                    guard let self, let pending = self.baselineWaiter else { return }
                    self.baselineWaiter = nil
                    pending.resume(throwing: Self.error("No timestamped window image received within 5 s of capture start"))
                }
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async {
            self.streamFailure = error
            self.baselineWaiter?.resume(throwing: error)
            self.baselineWaiter = nil
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let info = attachments.first, let status = info[.status] as? NSNumber,
              status.intValue == SCFrameStatus.complete.rawValue || (baseline.isEmpty && status.intValue == SCFrameStatus.started.rawValue),
              let displayTime = info[.displayTime] as? NSNumber, displayTime.uint64Value > 0,
              let pixels = CMSampleBufferGetImageBuffer(sample),
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return }

        let width = CGFloat(CVPixelBufferGetWidth(pixels)), height = CGFloat(CVPixelBufferGetHeight(pixels))
        let x0 = Int(ceil(width * crop.minX)), x1 = Int(floor(width * crop.maxX))
        let y0 = Int(ceil(height * crop.minY)), y1 = Int(floor(height * crop.maxY))
        guard x0 < x1, y0 < y1 else { return }
        let count = ((x1 - x0 + 1) / 2) * ((y1 - y0 + 1) / 2)
        let seed = baseline.count != count
        if scratch.count != count { scratch = Array(repeating: 0, count: count) }
        let required = min(6, count)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixels)
        var index = 0, changed = 0
        for y in stride(from: y0, to: y1, by: 2) {
            let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt32.self)
            for x in stride(from: x0, to: x1, by: 2) {
                let value = row[x]
                scratch[index] = value
                if !seed, changed < required {
                    let old = baseline[index]
                    if old != value && (abs(Int(old & 255) - Int(value & 255)) >= 18 ||
                        abs(Int((old >> 8) & 255) - Int((value >> 8) & 255)) >= 18 ||
                        abs(Int((old >> 16) & 255) - Int((value >> 16) & 255)) >= 18) { changed += 1 }
                }
                index += 1
            }
        }
        guard seed || changed >= required else { return }
        swap(&baseline, &scratch)
        if seed {
            baselineWaiter?.resume()
            baselineWaiter = nil
        } else {
            // displayTime and Darwin DispatchTime both use mach_absolute_time. Convert ticks
            // to uptime ns without overflowing the intermediate product on long uptimes.
            let ticks = displayTime.uint64Value
            let ns = (ticks / denom) * numer + (ticks % denom) * numer / denom
            if ns > (changes.last ?? 0) { changes.append(ns) }
        }
    }

    func times(from: UInt64, to: UInt64) -> [UInt64] {
        queue.sync { changes.filter { $0 >= from && $0 <= to } }
    }

    func stop() async throws {
        defer { try? capture.removeStreamOutput(self, type: .screen) }
        try await capture.stopCapture()
        if let failure = queue.sync(execute: { streamFailure }) { throw failure }
    }
}
