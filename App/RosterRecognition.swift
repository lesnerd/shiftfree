import Foundation
import Vision

enum RosterRecognition {
    static func words(in data: Data) throws -> [RosterWord] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(data: data).perform([request])
        var result: [RosterWord] = []
        for observation in request.results ?? [] {
            guard let value = observation.topCandidates(1).first else { continue }
            let string = value.string
            for part in string.split(whereSeparator: \.isWhitespace) {
                let range = part.startIndex..<part.endIndex
                let box = (try? value.boundingBox(for: range))?.boundingBox ?? observation.boundingBox
                result.append(RosterWord(text: String(part), box: box))
            }
        }
        return result
    }
}
