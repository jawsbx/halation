import CoreGraphics
import Foundation

/// A cover as separate red, green and blue, in ordinary sRGB from 0 to 1.
struct Pixels: Sendable {
    let side: Int
    var red, green, blue: [Float]

    init?(_ image: CGImage, side: Int = Plane.size) {
        self.side = side
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        // A cover that isn't square fills the square, from its middle.
        let scale = CGFloat(side) / CGFloat(min(image.width, image.height)), w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        context.draw(image, in: CGRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h))
        red = (0..<side * side).map { Float(bytes[$0 * 4]) / 255 }
        green = (0..<side * side).map { Float(bytes[$0 * 4 + 1]) / 255 }
        blue = (0..<side * side).map { Float(bytes[$0 * 4 + 2]) / 255 }
    }

    /// Makes a picture. `alpha` multiplies the colours when it's given.
    func image(alpha: [Float]? = nil) -> CGImage? {
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        func byte(_ v: Float) -> UInt8 { UInt8(max(0, min(255, (v * 255).rounded()))) }
        for i in 0..<side * side {
            let a = alpha?[i] ?? 1
            bytes[i * 4] = byte(red[i] * a); bytes[i * 4 + 1] = byte(green[i] * a); bytes[i * 4 + 2] = byte(blue[i] * a); bytes[i * 4 + 3] = byte(a)
        }
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: alpha == nil ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

extension Pixels {
    func blurred(_ sigma: Float) -> Pixels {
        var out = self
        out.red = Plane(side, values: red).blurred(sigma).values; out.green = Plane(side, values: green).blurred(sigma).values; out.blue = Plane(side, values: blue).blurred(sigma).values
        return out
    }
}
