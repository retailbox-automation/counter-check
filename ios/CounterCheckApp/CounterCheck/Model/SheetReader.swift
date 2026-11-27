import CCCore
import CoreGraphics
import Foundation
import ImageIO
import UIKit
import Vision

/// Photo of a sheet → Apple Vision text observations → sheet lines with prices in integer cents, on the phone.
/// Same Vision settings as the core measurement (accurate, no language correction; observation = box min x / min y).
enum SheetReader {
    struct Result: Sendable {
        var lines: [SheetLine]
        /// Shop charges, tax, fees printed under the services.
        var charges: [SheetLine]
        /// Form text dropped on a bulleted sheet (labels, headings).
        var dropped: Int
        var printedTotal: String?
        var observations: Int
        var ms: Int
    }

    enum Failure: Error { case noImage, noText }

    private final class Box: @unchecked Sendable {
        let image: CGImage
        let orientation: CGImagePropertyOrientation
        init(_ image: CGImage, _ orientation: CGImagePropertyOrientation) {
            self.image = image
            self.orientation = orientation
        }
    }

    static func read(_ image: UIImage) async throws -> Result {
        guard let cg = image.cgImage else { throw Failure.noImage }
        let box = Box(cg, CGImagePropertyOrientation(image.imageOrientation))
        return try await Task.detached(priority: .userInitiated) {
            let t0 = Date()
            let obs = try observations(box.image, orientation: box.orientation)
            guard !obs.isEmpty else { throw Failure.noText }
            let ordered = Rows.measurementOrder(obs)
            let total = Rows.printedTotalLine(ordered)
            let layout = Rows.layout(Rows.dropBelowTotal(Rows.rows(ordered, prices: .lenient), total: total))
            return Result(lines: Rows.sheetLines(layout.service), charges: Rows.chargeLines(layout.charges), dropped: layout.dropped,
                          printedTotal: total?.token ?? nil, observations: obs.count, ms: Int(Date().timeIntervalSince(t0) * 1000))
        }.value
    }

    static func observations(_ image: CGImage, orientation: CGImagePropertyOrientation) throws -> [Rows.Observation] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:]).perform([req])
        return (req.results ?? []).compactMap { o in
            guard let c = o.topCandidates(1).first else { return nil }
            return Rows.Observation(text: c.string, x: Double(o.boundingBox.minX), y: Double(o.boundingBox.minY), conf: Double(c.confidence))
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
