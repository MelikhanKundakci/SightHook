import CoreGraphics
import Foundation
@preconcurrency import Vision

public struct VisionOCREngine: OCRProviding {
    /// Vision runs on a dedicated concurrent queue rather than the Swift
    /// cooperative thread pool. `perform` is a synchronous, CPU-bound call, so
    /// blocking a cooperative thread would starve the rest of the app.
    private static let processingQueue = DispatchQueue(
        label: "com.sighthook.vision.ocr",
        qos: .userInitiated,
        attributes: .concurrent
    )

    public init() {}

    public func recognizeText(
        in image: CGImage,
        options: OCRRequestOptions
    ) async throws -> OCRResult {
        guard image.width > 0, image.height > 0 else {
            throw OCRError.emptyImage
        }

        let box = SendableImage(image: image)
        let requestBox = RequestBox(request: Self.makeRequest(options: options))
        let cancellation = CancellationFlag()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<OCRResult, Error>) in
                Self.processingQueue.async {
                    if cancellation.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    do {
                        let result = try Self.recognizeSynchronously(
                            image: box.image,
                            options: options,
                            request: requestBox.request
                        )
                        continuation.resume(returning: result)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            cancellation.cancel()
            requestBox.request.cancel()
        }
    }

    private static func makeRequest(options: OCRRequestOptions) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = options.accuracy == .accurate ? .accurate : .fast
        request.usesLanguageCorrection = options.usesLanguageCorrection
        request.automaticallyDetectsLanguage = options.automaticallyDetectsLanguage
        return request
    }

    private static func recognizeSynchronously(
        image: CGImage,
        options: OCRRequestOptions,
        request: VNRecognizeTextRequest
    ) throws -> OCRResult {
        let preparedImage: CGImage
        if options.boostsContrast {
            guard let processed = OCRImagePreprocessor.highContrastGrayscale(image) else {
                throw OCRError.preprocessingFailed
            }
            preparedImage = processed
        } else {
            preparedImage = image
        }

        let handler = VNImageRequestHandler(cgImage: preparedImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw OCRError.recognitionFailed(error.localizedDescription)
        }

        let observations = request.results ?? []
        return makeResult(from: observations)
    }

    private struct Observation {
        let text: String
        let confidence: Float
        let box: NormalizedRect
        let index: Int
    }

    private static func makeResult(
        from observations: [VNRecognizedTextObservation]
    ) -> OCRResult {
        let items: [Observation] = observations.enumerated().compactMap { index, observation in
            guard let candidate = observation.topCandidates(1).first else {
                return nil
            }

            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                return nil
            }

            return Observation(
                text: text,
                confidence: candidate.confidence,
                box: CoordinateMath.normalizedTopLeftRect(
                    fromBottomLeftUnitRect: observation.boundingBox
                ),
                index: index
            )
        }

        guard !items.isEmpty else {
            return .empty
        }

        let lines = groupIntoLines(items)
        let orderedItems = lines.flatMap { line in
            line.sorted(by: horizontalOrder)
        }

        let text = lines
            .map { line in
                line.sorted(by: horizontalOrder)
                    .map(\.text)
                    .joined(separator: " ")
            }
            .joined(separator: "\n")

        let averageConfidence = orderedItems.isEmpty
            ? 0
            : orderedItems.reduce(Float(0)) { $0 + $1.confidence } / Float(orderedItems.count)

        return OCRResult(
            text: text,
            lines: orderedItems.map {
                OCRLine(text: $0.text, confidence: $0.confidence, boundingBox: $0.box)
            },
            averageConfidence: averageConfidence
        )
    }

    /// Groups observations that vertically overlap into visual lines, then
    /// flattens them top-to-bottom and left-to-right. Every comparison includes
    /// a stable tie-breaker so OCR diffs never depend on Vision's delivery order.
    private static func groupIntoLines(_ items: [Observation]) -> [[Observation]] {
        let orderedByTop = items.sorted { lhs, rhs in
            if lhs.box.y != rhs.box.y {
                return lhs.box.y < rhs.box.y
            }
            if lhs.box.x != rhs.box.x {
                return lhs.box.x < rhs.box.x
            }
            return lhs.index < rhs.index
        }

        var lines: [[Observation]] = []

        for item in orderedByTop {
            guard let line = lines.last, !line.isEmpty else {
                lines.append([item])
                continue
            }

            let lineTop = line.map(\.box.y).min() ?? item.box.y
            let lineBottom = line.map { $0.box.y + $0.box.height }.max() ?? lineTop
            let lineHeight = lineBottom - lineTop
            let itemBottom = item.box.y + item.box.height

            let overlap = max(0, min(lineBottom, itemBottom) - max(lineTop, item.box.y))
            let minimumHeight = min(lineHeight, item.box.height)

            if minimumHeight > 0, overlap / minimumHeight >= 0.45 {
                if var mutableLine = lines.popLast() {
                    mutableLine.append(item)
                    lines.append(mutableLine)
                }
            } else {
                lines.append([item])
            }
        }

        return lines
    }

    private static func horizontalOrder(_ lhs: Observation, _ rhs: Observation) -> Bool {
        if lhs.box.x != rhs.box.x {
            return lhs.box.x < rhs.box.x
        }
        if lhs.box.y != rhs.box.y {
            return lhs.box.y < rhs.box.y
        }
        return lhs.index < rhs.index
    }
}

private struct SendableImage: @unchecked Sendable {
    let image: CGImage
}

private final class RequestBox: @unchecked Sendable {
    let request: VNRecognizeTextRequest

    init(request: VNRecognizeTextRequest) {
        self.request = request
    }
}

private final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}
