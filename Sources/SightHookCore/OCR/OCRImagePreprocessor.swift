import CoreGraphics
import Foundation

public enum OCRImagePreprocessor {
    /// Converts the image to grayscale and stretches its luminance range for
    /// faint terminal/UI text. The output is an opaque sRGB image with equal
    /// red, green, and blue channels.
    ///
    /// Contrast stretching uses the 2nd–98th luminance percentiles rather than
    /// the raw min/max, so a single stray black or white pixel cannot turn the
    /// stretch into a no-op.
    public static func highContrastGrayscale(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else {
            return nil
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }

        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue

        let processedImage: CGImage? = pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return nil
            }

            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

            let bytes = buffer.bindMemory(to: UInt8.self)
            let pixelCount = width * height
            var histogram = [Int](repeating: 0, count: 256)

            for index in stride(from: 0, to: bytes.count, by: 4) {
                let luminance = Self.luminance(
                    red: bytes[index],
                    green: bytes[index + 1],
                    blue: bytes[index + 2]
                )
                histogram[luminance] += 1
            }

            let (lowerBound, upperBound) = Self.clippedBounds(
                histogram: histogram,
                pixelCount: pixelCount
            )
            let span = upperBound - lowerBound

            if span <= 0 {
                let value = UInt8(clamping: lowerBound)
                for index in stride(from: 0, to: bytes.count, by: 4) {
                    bytes[index] = value
                    bytes[index + 1] = value
                    bytes[index + 2] = value
                    bytes[index + 3] = 255
                }
            } else {
                let scale = 255.0 / Double(span)
                for index in stride(from: 0, to: bytes.count, by: 4) {
                    let luminance = Self.luminance(
                        red: bytes[index],
                        green: bytes[index + 1],
                        blue: bytes[index + 2]
                    )
                    let stretched = Double(luminance - lowerBound) * scale
                    let value = UInt8(clamping: Int(stretched.rounded()))
                    bytes[index] = value
                    bytes[index + 1] = value
                    bytes[index + 2] = value
                    bytes[index + 3] = 255
                }
            }

            return context.makeImage()
        }

        return processedImage
    }

    /// Returns the 2nd and 98th percentile luminance values from a histogram.
    private static func clippedBounds(
        histogram: [Int],
        pixelCount: Int
    ) -> (lower: Int, upper: Int) {
        guard pixelCount > 0 else {
            return (0, 255)
        }

        let tailCount = max(1, Int((Double(pixelCount) * 0.02).rounded()))

        var cumulative = 0
        var lower = 0
        for value in 0...255 {
            cumulative += histogram[value]
            if cumulative >= tailCount {
                lower = value
                break
            }
        }

        cumulative = 0
        var upper = 255
        for value in stride(from: 255, through: 0, by: -1) {
            cumulative += histogram[value]
            if cumulative >= tailCount {
                upper = value
                break
            }
        }

        if upper < lower {
            // Degenerate histograms clamp to the only populated level.
            return (min(lower, upper), max(lower, upper))
        }
        return (lower, upper)
    }

    private static func luminance(red: UInt8, green: UInt8, blue: UInt8) -> Int {
        (299 * Int(red) + 587 * Int(green) + 114 * Int(blue)) / 1000
    }
}
