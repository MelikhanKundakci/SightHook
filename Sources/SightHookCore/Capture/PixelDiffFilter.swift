import CoreGraphics
import Foundation

public struct PixelDiffConfiguration: Hashable, Sendable {
    /// Longest edge of the downsampled comparison bitmap. Keeping this moderate
    /// is what makes the idle pre-filter nearly free compared to running Vision,
    /// while still preserving enough resolution to catch a single changed digit
    /// inside a large Retina crop.
    public var sampleDimension: Int
    public var channelTolerance: UInt8
    public var minimumChangedPixelRatio: Double
    /// A floor on the raw number of changed sampled pixels. This keeps a single
    /// stray pixel from counting as a change while still catching localized
    /// text updates that occupy only a handful of downsampled pixels.
    public var minimumChangedPixelCount: Int

    public init(
        sampleDimension: Int = 256,
        channelTolerance: UInt8 = 10,
        minimumChangedPixelRatio: Double = 0.0001,
        minimumChangedPixelCount: Int = 2
    ) {
        self.sampleDimension = max(1, sampleDimension)
        self.channelTolerance = channelTolerance
        self.minimumChangedPixelRatio = min(max(minimumChangedPixelRatio, 0), 1)
        self.minimumChangedPixelCount = max(1, minimumChangedPixelCount)
    }
}

public struct PixelDiffResult: Hashable, Sendable {
    public var changedPixelRatio: Double
    public var meanAbsoluteDifference: Double
    public var isSignificantChange: Bool
    public var dimensionsChanged: Bool

    public init(
        changedPixelRatio: Double,
        meanAbsoluteDifference: Double,
        isSignificantChange: Bool,
        dimensionsChanged: Bool = false
    ) {
        self.changedPixelRatio = changedPixelRatio
        self.meanAbsoluteDifference = meanAbsoluteDifference
        self.isSignificantChange = isSignificantChange
        self.dimensionsChanged = dimensionsChanged
    }
}

public struct PixelDiffFilter: Sendable {
    public let configuration: PixelDiffConfiguration

    public init(configuration: PixelDiffConfiguration = PixelDiffConfiguration()) {
        self.configuration = configuration
    }

    public func compare(_ current: CGImage, with previous: CGImage) -> PixelDiffResult {
        // Identical frames (the common idle case) short-circuit immediately.
        if current === previous {
            return PixelDiffResult(
                changedPixelRatio: 0,
                meanAbsoluteDifference: 0,
                isSignificantChange: false
            )
        }

        guard current.width == previous.width, current.height == previous.height else {
            return PixelDiffResult(
                changedPixelRatio: 1,
                meanAbsoluteDifference: 1,
                isSignificantChange: true,
                dimensionsChanged: true
            )
        }

        guard let currentPixels = sampledPixels(of: current),
              let previousPixels = sampledPixels(of: previous) else {
            return PixelDiffResult(
                changedPixelRatio: 1,
                meanAbsoluteDifference: 1,
                isSignificantChange: true
            )
        }

        let pixelCount = currentPixels.count / 4
        guard pixelCount > 0, previousPixels.count == currentPixels.count else {
            return PixelDiffResult(
                changedPixelRatio: 1,
                meanAbsoluteDifference: 1,
                isSignificantChange: true
            )
        }

        let tolerance = Int(configuration.channelTolerance)
        var changedPixels = 0
        var totalDifference = 0

        for index in stride(from: 0, to: currentPixels.count, by: 4) {
            let redDifference = abs(Int(currentPixels[index]) - Int(previousPixels[index]))
            let greenDifference = abs(Int(currentPixels[index + 1]) - Int(previousPixels[index + 1]))
            let blueDifference = abs(Int(currentPixels[index + 2]) - Int(previousPixels[index + 2]))
            let alphaDifference = abs(Int(currentPixels[index + 3]) - Int(previousPixels[index + 3]))

            totalDifference += redDifference + greenDifference + blueDifference + alphaDifference

            if max(redDifference, greenDifference, blueDifference, alphaDifference) > tolerance {
                changedPixels += 1
            }
        }

        let changedPixelRatio = Double(changedPixels) / Double(pixelCount)
        let meanAbsoluteDifference = Double(totalDifference) / Double(pixelCount * 4 * 255)
        let isSignificant = changedPixels >= configuration.minimumChangedPixelCount
            && changedPixelRatio >= configuration.minimumChangedPixelRatio

        return PixelDiffResult(
            changedPixelRatio: changedPixelRatio,
            meanAbsoluteDifference: meanAbsoluteDifference,
            isSignificantChange: isSignificant
        )
    }

    private func sampledPixels(of image: CGImage) -> [UInt8]? {
        let sourceWidth = image.width
        let sourceHeight = image.height
        guard sourceWidth > 0, sourceHeight > 0 else {
            return nil
        }

        let longestEdge = max(sourceWidth, sourceHeight)
        let scale = min(1, Double(configuration.sampleDimension) / Double(longestEdge))
        let targetWidth = max(1, Int((Double(sourceWidth) * scale).rounded(.toNearestOrAwayFromZero)))
        let targetHeight = max(1, Int((Double(sourceHeight) * scale).rounded(.toNearestOrAwayFromZero)))

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }

        var pixels = [UInt8](repeating: 0, count: targetWidth * targetHeight * 4)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue

        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: targetWidth,
                height: targetHeight,
                bitsPerComponent: 8,
                bytesPerRow: targetWidth * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return false
            }

            context.interpolationQuality = .medium
            // Fill with transparent rather than opaque black so dark text drawn
            // on a transparent background is not erased during sampling.
            context.setFillColor(CGColor(gray: 0, alpha: 0))
            context.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
            context.draw(
                image,
                in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
            )
            return true
        }

        return rendered ? pixels : nil
    }
}
