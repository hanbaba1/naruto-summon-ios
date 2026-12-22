import AVFoundation
import AVKit
import CoreMedia
import CoreImage
import UIKit

/// 画中画小窗：显示对面通灵/秘卷/替身/奥义冷却倒计时。
/// 数据来自 App Group（广播扩展自动识别写入），每 0.25 秒刷新一帧。
/// 喂帧方式沿用屏幕翻译工程第三轮修好的方案（timebase + DisplayImmediately + 420YpCbCr）。
@MainActor
final class PiPManager: NSObject, ObservableObject {
    @Published var isActive = false
    @Published var statusMessage = ""

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private var pipController: AVPictureInPictureController?
    private var hostView: UIView?
    private var refreshTimer: Timer?
    private let canvasSize = CGSize(width: 960, height: 540)

    func makeHostView() -> UIView {
        if let hostView { return hostView }
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 180))
        view.backgroundColor = .black
        displayLayer.frame = view.bounds
        displayLayer.videoGravity = .resizeAspectFill
        displayLayer.backgroundColor = UIColor.black.cgColor
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault,
                                        sourceClock: CMClockGetHostTimeClock(),
                                        timebaseOut: &timebase)
        if let timebase {
            CMTimebaseSetTime(timebase, time: .zero)
            CMTimebaseSetRate(timebase, rate: 1.0)
            displayLayer.controlTimebase = timebase
        }
        view.layer.addSublayer(displayLayer)
        hostView = view
        enqueueFrame()
        return view
    }

    func toggle() {
        if isActive { pipController?.stopPictureInPicture() } else { start() }
    }

    private func start() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            statusMessage = "这台设备不支持画中画"
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {}
        if pipController == nil {
            let source = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: displayLayer, playbackDelegate: self)
            let controller = AVPictureInPictureController(contentSource: source)
            controller.delegate = self
            controller.canStartPictureInPictureAutomaticallyFromInline = false
            controller.requiresLinearPlayback = false
            pipController = controller
        }
        enqueueFrame()
        pipController?.startPictureInPicture()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.enqueueFrame() }
        }
    }

    // MARK: - Rendering

    private func enqueueFrame() {
        guard let pixelBuffer = renderFrame(),
              let sampleBuffer = makeSampleBuffer(from: pixelBuffer) else { return }
        if displayLayer.status == .failed || displayLayer.requiresFlushToResumeDecoding {
            displayLayer.flush()
        }
        displayLayer.enqueue(sampleBuffer)
    }

    private func renderFrame() -> CVPixelBuffer? {
        let size = canvasSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let now = Date()
        let timers = Shared.loadTimers()
        let image = renderer.image { _ in
            UIColor(red: 0.07, green: 0.09, blue: 0.15, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))

            drawText("对面冷却（自动识别）", x: 36, y: 24, size: 40,
                     color: .white, weight: .bold)

            // 对面类别槽固定四行，没触发过显示「就绪」。
            let slots: [(String, String)] = [
                ("opp_通灵", "对面通灵"), ("opp_秘卷", "对面秘卷"),
                ("opp_替身", "对面替身"), ("opp_技能", "对面奥义"),
            ]
            var y: CGFloat = 96
            for (slotID, title) in slots {
                let timer = timers.first { $0.id == slotID }
                let left = timer?.remaining(at: now) ?? 0
                let detail = timer.map { $0.label.replacingOccurrences(of: "对面", with: "") } ?? ""
                drawText(title, x: 36, y: y, size: 38, color: .white, weight: .semibold)
                if left > 0 {
                    drawText(String(format: "%.1f", left), x: 330, y: y - 6, size: 52,
                             color: UIColor(red: 1, green: 0.62, blue: 0.1, alpha: 1), weight: .bold)
                    drawText(detail, x: 540, y: y + 4, size: 30,
                             color: UIColor(white: 0.75, alpha: 1), weight: .regular)
                    // 进度条
                    if let timer, timer.cooldown > 0 {
                        let w = CGFloat(1 - left / timer.cooldown) * 560
                        UIColor(white: 0.25, alpha: 1).setFill()
                        UIBezierPath(roundedRect: CGRect(x: 36, y: y + 52, width: 560, height: 8),
                                     cornerRadius: 4).fill()
                        UIColor(red: 1, green: 0.5, blue: 0.1, alpha: 1).setFill()
                        UIBezierPath(roundedRect: CGRect(x: 36, y: y + 52, width: max(0, w), height: 8),
                                     cornerRadius: 4).fill()
                    }
                } else {
                    drawText("就绪", x: 330, y: y - 6, size: 52,
                             color: UIColor(red: 0.2, green: 0.85, blue: 0.45, alpha: 1), weight: .bold)
                }
                y += 104
            }

            let status = Shared.defaults.string(forKey: Shared.Key.broadcastStatus) ?? ""
            if !status.isEmpty {
                drawText(status, x: 36, y: size.height - 44, size: 26,
                         color: UIColor(white: 0.6, alpha: 1), weight: .regular)
            }
        }
        guard let cgImage = image.cgImage else { return nil }
        var pixelBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, Int(size.width), Int(size.height),
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs as CFDictionary, &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }
        ciContext.render(CIImage(cgImage: cgImage), to: buffer,
                         bounds: CGRect(origin: .zero, size: size),
                         colorSpace: CGColorSpaceCreateDeviceRGB())
        return buffer
    }

    private func drawText(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat,
                          color: UIColor, weight: UIFont.Weight) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
        ]
        (text as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: attributes)
    }

    private func makeSampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription) == noErr,
            let formatDescription else { return nil }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 4),
            presentationTimeStamp: displayLayer.controlTimebase.map { CMTimebaseGetTime($0) }
                ?? CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer,
            formatDescription: formatDescription, sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer) == noErr,
            let sampleBuffer else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sampleBuffer
    }
}

extension PiPManager: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isActive = true
            self.statusMessage = "小窗已开启，切到游戏即可"
        }
    }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isActive = false
            self.refreshTimer?.invalidate()
            self.refreshTimer = nil
        }
    }
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in
            self.isActive = false
            self.statusMessage = "小窗开启失败：\(error.localizedDescription)"
        }
    }
}

extension PiPManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}
    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController) -> Bool { false }
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime, completion: @escaping @Sendable () -> Void) {
        completion()
    }
}
