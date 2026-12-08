import AVFoundation
import Foundation

/// Kleine Überraschungen beim Hinzufügen bestimmter Titel. Gesprochen wird mit der Systemstimme (keine Tonaufnahmen).
@MainActor
enum EasterEggs {
    private static let synth = AVSpeechSynthesizer()
    private static var lastPlayed = Date.distantPast

    private enum Egg {
        case starWars, harryPotter
    }

    private static func egg(for item: Item) -> Egg? {
        let text = "\(item.title) \(item.series)".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if text.contains("star wars") || text.contains("krieg der sterne") { return .starWars }
        if text.contains("harry potter") { return .harryPotter }
        return nil
    }

    /// Nach dem Einfügen eines neuen Artikels aufrufen. Höchstens alle 8 Sekunden, damit ein Stapel-Scan nicht nervt.
    static func added(_ item: Item) {
        guard !item.isWishlist, let egg = egg(for: item), Date.now.timeIntervalSince(lastPlayed) > 8 else { return }
        lastPlayed = .now
        let u: AVSpeechUtterance
        switch egg {
        case .starWars:
            u = AVSpeechUtterance(string: "I am your father")
            u.voice = AVSpeechSynthesisVoice(language: "en-US")
            u.pitchMultiplier = 0.5
            u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.75
        case .harryPotter:
            u = AVSpeechUtterance(string: "Voldemort")
            u.voice = AVSpeechSynthesisVoice(language: "en-GB")
            u.pitchMultiplier = 0.7
            u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.6
        }
        u.volume = 1
        synth.speak(u)
    }
}
