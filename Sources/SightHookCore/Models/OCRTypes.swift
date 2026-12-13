import Foundation

public enum OCRAccuracy: String, Codable, CaseIterable, Sendable {
    case accurate
    case fast

    public var displayName: String {
        switch self {
        case .accurate:
            return "Accurate"
        case .fast:
            return "Fast"
        }
    }
}

public struct OCRRequestOptions: Codable, Hashable, Sendable {
    public var accuracy: OCRAccuracy
    public var automaticallyDetectsLanguage: Bool
    public var usesLanguageCorrection: Bool
    public var boostsContrast: Bool

    public init(
        accuracy: OCRAccuracy = .accurate,
        automaticallyDetectsLanguage: Bool = true,
        usesLanguageCorrection: Bool = true,
        boostsContrast: Bool = false
    ) {
        self.accuracy = accuracy
        self.automaticallyDetectsLanguage = automaticallyDetectsLanguage
        self.usesLanguageCorrection = usesLanguageCorrection
        self.boostsContrast = boostsContrast
    }
}

public struct OCRLine: Codable, Hashable, Sendable {
    public var text: String
    public var confidence: Float
    public var boundingBox: NormalizedRect

    public init(text: String, confidence: Float, boundingBox: NormalizedRect) {
        self.text = text
        self.confidence = confidence
        self.boundingBox = boundingBox
    }
}

public struct OCRResult: Codable, Hashable, Sendable {
    public var text: String
    public var lines: [OCRLine]
    public var averageConfidence: Float

    public static let empty = OCRResult(text: "", lines: [], averageConfidence: 0)

    public init(text: String, lines: [OCRLine], averageConfidence: Float) {
        self.text = text
        self.lines = lines
        self.averageConfidence = averageConfidence
    }

    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
