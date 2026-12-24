import UIKit
import Vision

enum SubjectPlacement {
    static func position(for image: UIImage) -> WallPosition? {
        guard let cg = image.cgImage else { return nil }
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation))
        guard (try? handler.perform([request])) != nil,
              let result = request.results?.first as? VNSaliencyImageObservation,
              let boxes = result.salientObjects, !boxes.isEmpty else { return nil }
        func overlap(_ topFraction: CGFloat, _ bottomFraction: CGFloat) -> CGFloat {
            let zone = CGRect(x: 0, y: 1 - bottomFraction, width: 1, height: bottomFraction - topFraction)
            return boxes.reduce(0) { total, box in
                let i = box.boundingBox.intersection(zone)
                return total + (i.isNull ? 0 : i.width * i.height * CGFloat(box.confidence))
            }
        }
        return overlap(0.34, 0.6) <= overlap(0.52, 0.85) ? .upper : .lower
    }
}

private extension CGImagePropertyOrientation {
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
