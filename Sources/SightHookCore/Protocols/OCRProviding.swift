import CoreGraphics
import Foundation

public enum OCRError: Error, LocalizedError, Equatable, Sendable {
    case emptyImage
    case preprocessingFailed
    case recognitionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyImage:
            return "The image contains no pixels to recognize."
        case .preprocessingFailed:
            return "The OCR image preprocessor failed."
        case .recognitionFailed(let reason):
            return "Text recognition failed: \(reason)"
        }
    }
}

/// Abstraction over Vision so rules, coordination, and tests never depend on
/// Vision's runtime or screen content.
public protocol OCRProviding: Sendable {
    func recognizeText(in image: CGImage, options: OCRRequestOptions) async throws -> OCRResult
}
