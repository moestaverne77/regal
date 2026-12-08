import AppKit
import SwiftUI

/// Ein Schritt der Einrichtung: wie lange er dauert, was er bringt, wie er geht und woran Regal erkennt, dass er erledigt ist.
struct SetupStep: Identifiable {
    let id: String
    let symbol: String
    let color: Color
    let minutes: Int
    let wait: String?
    let title: String
    let benefit: String
    let steps: [String]
    let links: [(String, URL)]
    let helpTopic: String?
    let opensSettings: Bool
    let detect: () -> Bool
}

/// Damit der Assistent ein Hilfethema direkt öffnen kann.
@MainActor @Observable
final class HelpRouter {
    static let shared = HelpRouter()
    var topic: String?
}

/// Damit der Assistent in den Einstellungen direkt zu einem Feld springen kann.
@MainActor @Observable
final class SettingsRouter {
    static let shared = SettingsRouter()
    var target: String?
    /// Schritt-ID → Eintrag in den Einstellungen.
    static func target(for step: String) -> String { step == "ebaySell" ? "ruName" : step }
}

/// Gesamtstand der Einrichtung (für den Knopf im Hauptfenster).
@MainActor enum SetupProgress {
    static var manual: Set<String> { Set((UserDefaults.standard.string(forKey: "setupManualDone") ?? "").split(separator: ",").map(String.init)) }
    static func isDone(_ s: SetupStep) -> Bool { manual.contains(s.id) || s.detect() }
    static var finished: Int { SetupStep.all.filter(isDone).count }
    static var fraction: Double { SetupStep.all.isEmpty ? 1 : Double(finished) / Double(SetupStep.all.count) }
    /// Rot bis 40 %, Orange bis 80 %, danach Grün.
    static func color(_ f: Double) -> Color { f >= 0.8 ? .green : (f >= 0.4 ? .orange : .red) }
    /// Ab 80 % darf der Knopf ausgeblendet werden.
    static func canHide(_ f: Double) -> Bool { f >= 0.8 }
}

/// Einrichtungsassistent (Hilfe › Einrichtungsassistent): alle Zugänge und Funktionen, sortiert nach Aufwand.
struct SetupAssistantView: View {
    @Environment(\.openWindow) private var openWindow
    @AppStorage("setupManualDone") private var manualRaw = ""
    @State private var expanded: Set<String> = []
    @State private var tick = 0
    @AppStorage("setupButtonHidden") private var buttonHidden = false

    private var manual: Set<String> { Set(manualRaw.split(separator: ",").map(String.init)) }
    private func isDone(_ s: SetupStep) -> Bool { _ = tick; return manual.contains(s.id) || s.detect() }
    private func setManual(_ s: SetupStep, _ on: Bool) {
        var m = manual
        if on { m.insert(s.id) } else { m.remove(s.id) }
        manualRaw = m.sorted().joined(separator: ",")
    }

    private var open: [SetupStep] { SetupStep.all.filter { !isDone($0) }.sorted { $0.minutes < $1.minutes } }
    private var done: [SetupStep] { SetupStep.all.filter { isDone($0) } }
    private var remainingMinutes: Int { open.reduce(0) { $0 + $1.minutes } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if open.isEmpty {
                    Label("Alles eingerichtet. Viel Freude mit Regal!", systemImage: "party.popper.fill")
                        .font(.title3.weight(.semibold)).foregroundStyle(.green)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Als Nächstes").font(.title3.bold())
                        Text("Sortiert nach Aufwand: Was am schnellsten geht, steht oben. Alles ist freiwillig und jederzeit nachholbar.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(Array(open.enumerated()), id: \.element.id) { n, step in
                        card(step, done: false, highlight: n == 0)
                    }
                }
                if !done.isEmpty {
                    Text("Erledigt").font(.title3.bold()).padding(.top, 6)
                    ForEach(done) { card($0, done: true, highlight: false) }
                }
                if SetupProgress.canHide(SetupProgress.fraction) {
                    Toggle("Knopf „Einrichtung“ im Hauptfenster ausblenden", isOn: $buttonHidden)
                        .toggleStyle(.checkbox)
                    Text("Der Assistent bleibt immer über Hilfe › Einrichtungsassistent und das Mehr-Menü erreichbar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Deine Zugangsdaten liegen im Schlüsselbund deines Macs und gehen nur an den jeweiligen Dienst. Regal läuft auch ohne jede Einrichtung: Scannen, Bücher, Musik und Cover funktionieren sofort.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 620, minHeight: 520)
        .background(.background)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in tick += 1 }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in tick += 1 }
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in tick += 1 }   // Eingaben in den Einstellungen sofort erkennen
        .onAppear { tick += 1; if let first = open.first { expanded.insert(first.id) } }
    }

    // MARK: Kopf

    private var header: some View {
        let total = SetupStep.all.count
        let finished = done.count
        return HStack(spacing: 20) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 9)
                Circle().trim(from: 0, to: total == 0 ? 0 : CGFloat(finished) / CGFloat(total))
                    .stroke(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut, value: finished)
                VStack(spacing: 0) {
                    Text("\(finished)").font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("von \(total)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 6) {
                Text("Einrichtungsassistent").font(.system(size: 28, weight: .bold, design: .rounded))
                Text("Hol das Beste aus Regal heraus. Hier siehst du, was noch fehlt, wie lange es dauert und was es dir bringt.")
                    .foregroundStyle(.secondary)
                if remainingMinutes > 0 {
                    Label("Noch etwa \(remainingMinutes) Minuten für alles", systemImage: "clock")
                        .font(.callout.weight(.medium)).foregroundStyle(.blue)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: [.blue.opacity(0.14), .purple.opacity(0.10)],
                                                                          startPoint: .topLeading, endPoint: .bottomTrailing)))
    }

    // MARK: Karte

    private func card(_ step: SetupStep, done: Bool, highlight: Bool) -> some View {
        let isOpen = expanded.contains(step.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { if isOpen { expanded.remove(step.id) } else { expanded.insert(step.id) } }
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(done ? Color.green.gradient : step.color.gradient).frame(width: 44, height: 44)
                        Image(systemName: done ? "checkmark" : step.symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(step.title).font(.headline)
                            if highlight { chip(String(localized: "Empfohlen"), .blue) }
                        }
                        Text(step.benefit).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    Spacer()
                    if !done {
                        VStack(alignment: .trailing, spacing: 3) {
                            chip(String(localized: "ca. \(step.minutes) Min."), .secondary)
                            if let w = step.wait { chip(w, .orange) }
                        }
                    }
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                Divider().padding(.vertical, 12)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(step.steps.enumerated()), id: \.offset) { n, text in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(n + 1)").font(.caption.bold()).foregroundStyle(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(step.color.gradient))
                            Text(LocalizedStringKey(text)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                    HStack {
                        ForEach(Array(step.links.enumerated()), id: \.offset) { _, l in
                            Link(destination: l.1) { Label(l.0, systemImage: "arrow.up.right.square") }
                        }
                        if step.opensSettings {
                            Button("Einstellungen öffnen", systemImage: "gearshape") {
                                SettingsRouter.shared.target = SettingsRouter.target(for: step.id)
                                openWindow(id: "settings")
                            }
                        }
                        if let topic = step.helpTopic {
                            Button("Ausführliche Hilfe", systemImage: "questionmark.circle") {
                                HelpRouter.shared.topic = topic
                                openWindow(id: "help")
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 4)
                    let auto = step.detect()
                    if !auto {
                        Toggle("Als erledigt markieren", isOn: Binding(get: { manual.contains(step.id) }, set: { setManual(step, $0) }))
                            .toggleStyle(.checkbox).font(.callout)
                    } else {
                        Label("Regal hat die Einrichtung erkannt.", systemImage: "checkmark.circle").font(.callout).foregroundStyle(.green)
                    }
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(highlight ? Color.blue.opacity(0.08) : Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(highlight ? Color.blue.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: highlight ? 1.5 : 1))
        .opacity(done ? 0.75 : 1)
    }

    private func chip(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}
