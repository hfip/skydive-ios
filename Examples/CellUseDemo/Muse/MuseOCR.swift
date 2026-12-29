import CellUse
import CoreGraphics
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import Vision

enum MuseOCR {
    static func jpeg(from image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let clamped = min(0.85, max(0.3, quality))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: clamped] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    static func recognize(_ image: CGImage) async -> [MuseOCRHit] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let hits: [MuseOCRHit] = observations.compactMap { observation in
                    guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
                    let box = observation.boundingBox
                    // Vision boxes are normalized with origin at lower left.
                    let x = box.midX
                    let y = 1 - box.midY
                    return MuseOCRHit(text: text, x: x, y: y, w: box.width, h: box.height)
                }
                continuation.resume(returning: hits)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US", "ar-SA"]
            let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
            do { try handler.perform([request]) }
            catch { continuation.resume(returning: []) }
        }
    }

    static func payload(_ hits: [MuseOCRHit], width: Int, height: Int) -> [[String: Any]] {
        hits.map { hit in
            [
                "text": hit.text,
                "x": Int((hit.x * Double(width)).rounded()),
                "y": Int((hit.y * Double(height)).rounded()),
                "w": Int((hit.w * Double(width)).rounded()),
                "h": Int((hit.h * Double(height)).rounded())
            ]
        }
    }
}
