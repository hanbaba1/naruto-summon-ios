import CoreImage
import CoreMedia
import Foundation
import QuartzCore
import ReplayKit
import Vision

/// 广播扩展：每约 0.7 秒 OCR 一帧画面文字，识别到通灵兽名/秘卷名/
/// 替身/奥义关键词就自动开始对应冷却计时（写 App Group，主 App 小窗读取）。
/// 扩展内存上限约 50MB：降采样后识别，一次只跑一个 OCR，不留帧。
final class SampleHandler: RPBroadcastSampleHandler {
    private let queue = DispatchQueue(label: "summontimer.broadcast", qos: .userInitiated)
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private var lastOCRTime: TimeInterval = 0
    private var busy = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        Shared.defaults.set("广播已开启，正在自动识别对面通灵/秘卷/替身…",
                            forKey: Shared.Key.broadcastStatus)
    }

    override func broadcastFinished() {
        Shared.defaults.set("广播已停止", forKey: Shared.Key.broadcastStatus)
    }

    override func processSampleBuffer(
        _ sampleBuffer: CMSampleBuffer,
        with sampleBufferType: RPSampleBufferType
    ) {
        guard sampleBufferType == .video else { return }
        let now = CACurrentMediaTime()
        guard now - lastOCRTime >= 0.7, !busy else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let orientation = Self.orientation(of: sampleBuffer)
        lastOCRTime = now
        busy = true
        queue.async { [weak self] in
            guard let self else { return }
            autoreleasepool { self.recognize(pixelBuffer: pixelBuffer, orientation: orientation) }
            self.busy = false
        }
    }

    private static func orientation(of sampleBuffer: CMSampleBuffer) -> CGImagePropertyOrientation {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false),
              CFArrayGetCount(attachments) > 0 else { return .up }
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFDictionary.self)
        guard let raw = CFDictionaryGetValue(
                dict, Unmanaged.passUnretained(RPVideoSampleOrientationKey as CFString).toOpaque())
        else { return .up }
        let number = unsafeBitCast(raw, to: NSNumber.self)
        return CGImagePropertyOrientation(rawValue: number.uint32Value) ?? .up
    }

    private func recognize(pixelBuffer: CVPixelBuffer,
                           orientation: CGImagePropertyOrientation) {
        // 横屏游戏画面，降到宽 1280 识别：够读通灵/秘卷名字，又不卡。
        var image = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return }
        if extent.origin != .zero {
            image = image.transformed(by: CGAffineTransform(translationX: -extent.origin.x,
                                                            y: -extent.origin.y))
        }
        let scale = min(1, 1280 / extent.width)
        if scale < 1 {
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        guard let cgImage = ciContext.createCGImage(image, from: image.extent) else { return }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false   // 专有名词别被纠错改掉
        request.minimumTextHeight = 0.01

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        guard (try? handler.perform([request])) != nil else { return }

        let text = (request.results ?? [])
            .compactMap { $0.topCandidates(1).first }
            .filter { $0.confidence > 0.4 }
            .map(\.string)
            .joined(separator: " ")
        guard !text.isEmpty else { return }

        for rule in Shared.matchRules(in: text) {
            Shared.trigger(rule: rule)
        }
    }
}
