// Average screen updates per second of the main display, via ScreenCaptureKit.
// This is how often the picture changes (0 on a still desktop), not a game's internal FPS.
// Needs the Screen Recording permission; frames are only counted, never stored.
import CoreGraphics
import CoreMedia
import ScreenCaptureKit

final class FPSCounter: NSObject, SCStreamOutput {
    private let queue = DispatchQueue(label: "fps")
    private var stream: SCStream?
    private var running = false
    private var asked = false
    private var frames = 0
    private var since = Date()

    var allowed: Bool { CGPreflightScreenCaptureAccess() }

    func start() {
        guard !running else { return }
        guard allowed else {
            if !asked { asked = true; CGRequestScreenCaptureAccess() }
            return
        }
        running = true
        Task {
            do {
                guard let display = try await SCShareableContent.current.displays.first else { throw Failure("no display") }
                let config = SCStreamConfiguration()
                config.width = 64 // only the frame timing matters
                config.height = 64
                config.minimumFrameInterval = CMTime(value: 1, timescale: 240)
                let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []),
                                      configuration: config, delegate: nil)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await stream.startCapture()
                await MainActor.run {
                    if self.running { self.stream = stream; _ = self.average() } else { stream.stopCapture(completionHandler: nil) }
                }
            } catch {
                await MainActor.run { self.running = false }
            }
        }
    }

    func stop() {
        running = false
        stream?.stopCapture(completionHandler: nil)
        stream = nil
    }

    /// Average since the previous call.
    func average() -> Double {
        queue.sync {
            let fps = Double(frames) / max(Date().timeIntervalSince(since), 0.1)
            frames = 0
            since = Date()
            return fps
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        if info?.first?[.status] as? Int == SCFrameStatus.complete.rawValue { frames += 1 }
    }
}
