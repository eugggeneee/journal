import Foundation
import CoreGraphics
import ImageIO
import Vision

struct Recognized: Codable {
    let text: String
    let confidence: Float
    let x, y, width, height: Double
}

struct NativeRegion: Codable {
    let width, height, points: Int
}

struct Frame: Codable {
    let width, height: Int
    let languages: [String]
    let text: [Recognized]
    let neutralTimerRegions: [NativeRegion]
}

// Get connected background components from the actual simulator screenshot.
// The stock Journal fixture uses #CCD4F6 for the light timer container.
func timerRegions(_ image: CGImage) -> [NativeRegion] {
    let width = image.width, height = image.height, step = 9
    let stride = width * 4, columns = width / step, rows = height / step
    var buffer = [UInt8](repeating: 0, count: stride * height)
    return buffer.withUnsafeMutableBytes { rawBuffer in
        guard let rgb = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: rawBuffer.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: stride, space: rgb,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        let pixels = rawBuffer.bindMemory(to: UInt8.self)
        var mask = [Bool](repeating: false, count: columns * rows)
        for y in 0..<rows {
            for x in 0..<columns {
                let p = y * step * stride + x * step * 4
                mask[y * columns + x] = abs(Int(pixels[p]) - 204) <= 7
                    && abs(Int(pixels[p + 1]) - 212) <= 7 && abs(Int(pixels[p + 2]) - 246) <= 7
            }
        }
        var result: [NativeRegion] = []
        for i in mask.indices where mask[i] {
            var queue = [i], head = 0, lx = columns, rx = 0, ty = rows, by = 0
            mask[i] = false
            while head < queue.count {
                let pos = queue[head]
                head += 1
                let x = pos % columns, y = pos / columns
                lx = min(lx, x); rx = max(rx, x); ty = min(ty, y); by = max(by, y)
                let neighbors = [x > 0 ? pos - 1 : -1,
                                 x + 1 < columns ? pos + 1 : -1,
                                 y > 0 ? pos - columns : -1,
                                 y + 1 < rows ? pos + columns : -1]
                for n in neighbors where n >= 0 && mask[n] {
                    mask[n] = false
                    queue.append(n)
                }
            }
            if queue.count >= 400 {
                result.append(.init(width: (rx - lx + 1) * step, height: (by - ty + 1) * step,
                                    points: queue.count))
            }
        }
        return Array(result.sorted { $0.points > $1.points }.prefix(8))
    }
}

guard CommandLine.arguments.count == 2,
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == 1206, image.height == 2622
else { fatalError("Expected an unmodified native iPhone 17 PNG") }
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = true
let supported = try request.supportedRecognitionLanguages()
let requested = ["en-US", "ru-RU"].filter { supported.contains($0) }
guard !requested.isEmpty else { fatalError("No matching Vision recognition languages") }
request.recognitionLanguages = requested
try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
let rows = (request.results ?? []).compactMap { observation -> Recognized? in
    guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.55 else { return nil }
    let b = observation.boundingBox, w = Double(image.width), h = Double(image.height)
    return .init(text: candidate.string, confidence: candidate.confidence,
                 x: Double(b.minX) * w, y: (1 - Double(b.maxY)) * h,
                 width: Double(b.width) * w, height: Double(b.height) * h)
}
let encoded = try JSONEncoder().encode(Frame(width: image.width, height: image.height, languages: requested,
                                              text: rows, neutralTimerRegions: timerRegions(image)))
FileHandle.standardOutput.write(encoded)
