import ActivityKit
import CoreMedia
import Foundation
import ReplayKit
import RPHCore
import WidgetKit

final class SampleHandler: RPBroadcastSampleHandler {
    private enum LiveEvent {
        case update(ActivityContent<RPHActivity.ContentState>, Date)
        case end
    }

    private let store = SharedConfiguration.makeStore()
    private let queue = DispatchQueue(label: "RPHSampleHandler")
    private var heartbeat: DispatchSourceTimer?
    private var liveEvents: AsyncStream<LiveEvent>.Continuation?
    private var liveTask: Task<Void, Never>?
    private var detector = ReelDetector()
    private var record = TrackingRecord()
    private var lastSampleTime = -Double.infinity
    private var running = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        queue.sync {
            do {
                record = try store.load()
                record.start(at: Date())
                try store.save(record)
            } catch {
                finishBroadcastWithError(error)
                return
            }
            running = true
            detector = ReelDetector()
            lastSampleTime = -.infinity
            liveTask?.cancel()
            let (stream, continuation) = AsyncStream<LiveEvent>.makeStream(bufferingPolicy: .bufferingNewest(1))
            liveEvents = continuation
            liveTask = Task {
                RPHActivity.log.info("Broadcast Live Activity consumer started")
                for await event in stream {
                    guard !Task.isCancelled else { return }
                    switch event {
                    case .update(let content, let observedAt):
                        await RPHActivity.update(content, observedAt: observedAt)
                    case .end: await RPHActivity.end()
                    }
                }
            }
            publish()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 15, repeating: 15)
            timer.setEventHandler { [weak self] in self?.persistHeartbeat() }
            timer.resume()
            heartbeat = timer
        }
    }

    override func broadcastPaused() {
        queue.sync {
            detector.resetFrames()
            lastSampleTime = -.infinity
        }
    }

    override func broadcastFinished() {
        queue.sync {
            heartbeat?.cancel()
            heartbeat = nil
            if running {
                record.stop(at: Date())
                if (try? store.save(record)) != nil {
                    SharedConfiguration.postChange()
                    WidgetCenter.shared.reloadTimelines(ofKind: SharedConfiguration.widgetKind)
                }
            }
            running = false
            liveEvents?.yield(.end)
            liveEvents?.finish()
            liveEvents = nil
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        queue.sync {
            let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
            guard running, time.isFinite,
                  time < lastSampleTime || time - lastSampleTime >= 0.12,
                  let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            lastSampleTime = time
            guard let luma = downsample(buffer) else {
                detector.resetFrames()
                return
            }
            if detector.ingest(luma, at: time) { persistHeartbeat(detectedReel: true) }
        }
    }

    private func persistHeartbeat(detectedReel: Bool = false) {
        guard running else { return }
        record.heartbeat(at: Date(), detectedReel: detectedReel)
        do {
            try store.save(record)
            publish(detectedReel: detectedReel)
        } catch {
            RPHActivity.log.error("Broadcast could not save tracking data: \(error.localizedDescription, privacy: .private)")
            running = false
            finishBroadcastWithError(error)
        }
    }

    private func publish(detectedReel: Bool = false) {
        let now = Date()
        let content = RPHActivity.content(for: record, at: now)
        RPHActivity.log.info("Broadcast saved snapshot; count=\(content.state.count, privacy: .public), detectedReel=\(detectedReel, privacy: .public)")
        SharedConfiguration.postChange()
        liveEvents?.yield(.update(content, now))
    }

    private func downsample(_ buffer: CVPixelBuffer) -> [UInt8]? {
        let format = CVPixelBufferGetPixelFormatType(buffer)
        let planar = format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            || format == kCVPixelFormatType_420YpCbCr8Planar
        guard planar || format == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = planar ? CVPixelBufferGetWidthOfPlane(buffer, 0) : CVPixelBufferGetWidth(buffer)
        let height = planar ? CVPixelBufferGetHeightOfPlane(buffer, 0) : CVPixelBufferGetHeight(buffer)
        let stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
        guard height > width, width > 0,
              let base = planar ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer) else {
            return nil
        }
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var luma = [UInt8](repeating: 0, count: ReelDetector.width * ReelDetector.height)
        for y in 0..<ReelDetector.height {
            let row = bytes + ((2 * y + 1) * height / (2 * ReelDetector.height)) * stride
            for x in 0..<ReelDetector.width {
                let column = (2 * x + 1) * width / (2 * ReelDetector.width)
                let value: UInt8
                if planar {
                    value = row[column]
                } else {
                    let pixel = row + column * 4
                    let blue = 29 * Int(pixel[0])
                    let green = 150 * Int(pixel[1])
                    let red = 77 * Int(pixel[2])
                    value = UInt8((blue + green + red) >> 8)
                }
                luma[y * ReelDetector.width + x] = value
            }
        }
        return luma
    }
}
