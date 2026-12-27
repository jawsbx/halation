import CoreImage
import Foundation
import Vision

/// What was found on one cover. Everything is worked out on this Mac.
struct CoverFindings: Codable, Equatable, Sendable {
    var cutout: Cutout?
    var face: CGRect?               // the area holding the faces, in cover pixels
    var reason: String?             // why there's no cut-out, for checking only
}

enum CoverReader {
    /// Takes about a second. Never call it on the main thread.
    static func read(_ image: CGImage, _ pixels: Pixels) -> (findings: CoverFindings, cutout: CGImage?) {
        let handler = VNImageRequestHandler(cgImage: image), side = Double(pixels.side)
        let subject = VNGenerateForegroundInstanceMaskRequest(), faces = VNDetectFaceRectanglesRequest()
        let words = VNRecognizeTextRequest(), areas = VNDetectTextRectanglesRequest()
        words.recognitionLevel = .accurate; words.usesLanguageCorrection = false; words.minimumTextHeight = 0.02
        areas.reportCharacterBoxes = true
        // Each part can fail alone.
        for request in [subject, faces, words, areas] as [VNRequest] { try? handler.perform([request]) }
        func box(_ b: CGRect) -> CGRect { CGRect(x: b.minX * side, y: (1 - b.maxY) * side, width: b.width * side, height: b.height * side) }

        var findings = CoverFindings()
        findings.face = area(of: (faces.results ?? []).map { box($0.boundingBox) }, side: side)
        guard let result = subject.results?.first, let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler), let found = plane(buffer, pixels.side) else {
            findings.reason = CutoutMaker.Reject.nothingFound.rawValue
            return (findings, nil)
        }
        do {
            let mask = try CutoutMaker.visible(CutoutMaker.clean(found), pixels)
            var text = (words.results ?? []).map { Lettering.Found(text: $0.topCandidates(1).first?.string ?? "", box: box($0.boundingBox)) }
            // Lettering too unusual to read is still found by its shape.
            for area in (areas.results ?? []).map({ box($0.boundingBox) }) where !text.contains(where: { let both = $0.box.intersection(area); return !both.isNull && both.width * both.height > 0.3 * area.width * area.height }) { text.append(.init(text: "", box: area)) }
            // Every line of the title, or none of them.
            let boxes = Lettering.pick(text, subject: Mask(found)), lines = boxes.map { Lettering.letters(pixels, in: $0) }
            var letters: Plane?
            if !lines.isEmpty, lines.allSatisfy({ $0 != nil }) {
                letters = lines.compactMap(\.self).dropFirst().reduce(lines[0]!) { a, b in Plane(a.side, values: zip(a.values, b.values).map(max)) }
            }
            let (cutout, picture) = CutoutMaker.make(pixels, found: found, mask: mask, letters: letters)
            findings.cutout = picture == nil ? nil : cutout
            return (findings, picture)
        } catch { findings.reason = error.rawValue; return (findings, nil) }
    }

    /// One area for all the faces, or the largest face if they don't fit on screen together.
    static func area(of faces: [CGRect], side: Double) -> CGRect? {
        let real = faces.filter { $0.height >= 0.04 * side }
        guard let largest = real.max(by: { $0.height < $1.height }) else { return nil }
        let all = real.reduce(largest) { $0.union($1) }
        return all.height * 1.2 > 0.5 * side ? largest : all
    }

    static func plane(_ buffer: CVPixelBuffer, _ side: Int) -> Plane? {
        let image = CIImage(cvPixelBuffer: buffer), scale = CGFloat(side) / min(image.extent.width, image.extent.height)
        let fitted = image.samplingLinear().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let area = CGRect(x: ((fitted.extent.width - CGFloat(side)) / 2).rounded(), y: ((fitted.extent.height - CGFloat(side)) / 2).rounded(), width: CGFloat(side), height: CGFloat(side))
        var out = Plane(side)
        out.values.withUnsafeMutableBytes { CIContext(options: [.workingColorSpace: NSNull()]).render(fitted, toBitmap: $0.baseAddress!, rowBytes: side * 4, bounds: area, format: .Rf, colorSpace: nil) }
        return out
    }
}
