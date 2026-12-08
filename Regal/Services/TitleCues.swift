import AVFoundation
import Foundation

/// Akustische Rückmeldung beim Hinzufügen bestimmter Titel.
/// Liegt im Programm eine passende Audiodatei (cue-starwars / cue-harrypotter, m4a, mp3 oder wav), wird sie abgespielt;
/// sonst spricht die beste installierte Systemstimme den Text.
@MainActor
enum TitleCues {
    private static let synth = AVSpeechSynthesizer()
    private static var player: AVAudioPlayer?
    private static var lastPlayed = Date.distantPast

    private enum Cue {
        case starWars, harryPotter

        var file: String { self == .starWars ? "cue-starwars" : "cue-harrypotter" }
        var text: String { self == .starWars ? "I am your father" : "Voldemort" }
        var language: String { self == .starWars ? "en-US" : "en-GB" }
        /// Bevorzugte Stimmen (tief, ruhig), falls installiert.
        var names: [String] { self == .starWars ? ["Evan", "Alex", "Tom", "Aaron"] : ["Daniel", "Oliver", "Arthur", "Malcolm"] }
        var pitch: Float { self == .starWars ? 0.55 : 0.75 }
        var rate: Float { AVSpeechUtteranceDefaultSpeechRate * (self == .starWars ? 0.72 : 0.55) }
    }

    private static func cue(for item: Item) -> Cue? {
        let text = "\(item.title) \(item.series)".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if text.contains("star wars") || text.contains("krieg der sterne") { return .starWars }
        if text.contains("harry potter") { return .harryPotter }
        return nil
    }

    /// Nach dem Einfügen eines neuen Artikels aufrufen. Höchstens alle 8 Sekunden, damit ein Stapel-Scan nicht nervt.
    static func added(_ item: Item) {
        guard !item.isWishlist, let cue = cue(for: item), Date.now.timeIntervalSince(lastPlayed) > 8 else { return }
        lastPlayed = .now
        if playFile(cue) { return }
        let u = AVSpeechUtterance(string: cue.text)
        u.voice = bestVoice(cue)
        u.pitchMultiplier = cue.pitch
        u.rate = cue.rate
        u.volume = 1
        u.preUtteranceDelay = 0.15
        synth.speak(u)
    }

    private static func playFile(_ cue: Cue) -> Bool {
        for ext in ["m4a", "mp3", "wav", "aif"] {
            if let url = Bundle.main.url(forResource: cue.file, withExtension: ext),
               let p = try? AVAudioPlayer(contentsOf: url) {
                player = p
                p.play()
                return true
            }
        }
        return false
    }

    /// Hochwertigste installierte Stimme der Sprache (Premium vor Erweitert vor Standard), bevorzugt eine der genannten.
    private static func bestVoice(_ cue: Cue) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == cue.language }
        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            let q: Int
            switch v.quality {
            case .premium: q = 2
            case .enhanced: q = 1
            default: q = 0
            }
            let preferred = cue.names.contains { v.name.hasPrefix($0) } ? 1 : 0
            return q * 10 + preferred
        }
        return voices.max { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: cue.language)
    }
}
