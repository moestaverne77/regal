import CoreImage
import UIKit
import Vision

/// Ordnet Kartentreffer nach Ähnlichkeit mit dem Foto der Karte. Läuft ganz auf dem Gerät (Vision-Bildabdruck).
enum CardRanker {
    /// Bringt die Treffer, die dem Foto am ähnlichsten sind, nach vorn. Treffer mit passender Sammlernummer bekommen einen Bonus.
    static func rank(photo: UIImage, drafts: [ItemDraft], number: String?) async -> [ItemDraft] {
        let cards = drafts.filter { $0.kind == .card && $0.coverURL != nil }
        guard cards.count > 1, let cg = prepared(photo, cropToCard: true), let mine = featurePrint(cg) else { return drafts }
        let top = Array(cards.prefix(10))
        var scores: [UUID: Float] = [:]
        await withTaskGroup(of: (UUID, Float?).self) { group in
            for d in top {
                group.addTask {
                    guard let url = d.coverURL,
                          let data = await LookupService().coverData(from: url),
                          let cover = UIImage(data: data)?.cgImage,
                          let fp = featurePrint(cover) else { return (d.id, nil) }
                    var dist: Float = 0
                    do { try mine.computeDistance(&dist, to: fp) } catch { return (d.id, nil) }
                    return (d.id, dist)
                }
            }
            for await (id, s) in group { if let s { scores[id] = s } }
        }
        let wanted = number.map { Catalogs.normNumber($0.split(separator: "/").first.map(String.init) ?? $0) }
        func score(_ d: ItemDraft) -> Float {
            guard let s = scores[d.id] else { return .greatestFiniteMagnitude }
            if let wanted, let r = d.creator.range(of: "#"),
               Catalogs.normNumber(String(d.creator[r.upperBound...])) == wanted { return s - 0.15 }
            return s
        }
        let ranked = top.sorted { score($0) < score($1) }
        let rankedIDs = Set(ranked.map(\.id))
        return ranked + drafts.filter { !rankedIDs.contains($0.id) }
    }

    private static func featurePrint(_ cg: CGImage) -> VNFeaturePrintObservation? {
        let req = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        return req.results?.first
    }

    /// Dreht das Foto aufrecht, verkleinert es und schneidet die Karte (größtes Rechteck) entzerrt aus.
    static func prepared(_ photo: UIImage, cropToCard: Bool) -> CGImage? {
        let maxSide: CGFloat = 1000
        let scale = min(1, maxSide / max(photo.size.width, photo.size.height))
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        let upright = UIGraphicsImageRenderer(size: size).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
        guard let cg = upright.cgImage else { return nil }
        guard cropToCard else { return cg }
        let req = VNDetectRectanglesRequest()
        req.minimumAspectRatio = 0.4
        req.maximumAspectRatio = 1.0
        req.minimumSize = 0.3
        req.quadratureTolerance = 25
        req.maximumObservations = 1
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        guard let r = req.results?.first else { return cg }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        func v(_ p: CGPoint) -> CIVector { CIVector(x: p.x * w, y: p.y * h) }
        guard let f = CIFilter(name: "CIPerspectiveCorrection") else { return cg }
        f.setValue(CIImage(cgImage: cg), forKey: kCIInputImageKey)
        f.setValue(v(r.topLeft), forKey: "inputTopLeft")
        f.setValue(v(r.topRight), forKey: "inputTopRight")
        f.setValue(v(r.bottomLeft), forKey: "inputBottomLeft")
        f.setValue(v(r.bottomRight), forKey: "inputBottomRight")
        guard let out = f.outputImage, let cropped = CIContext().createCGImage(out, from: out.extent) else { return cg }
        return cropped
    }
}
