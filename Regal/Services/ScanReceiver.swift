import Foundation
import MultipeerConnectivity
import SwiftData

/// Empfängt Strichcodes vom iPhone (App „Regal Scanner“) im lokalen Netz.
/// Gekoppelt wird über einen sechsstelligen Code; nur wer ihn kennt, darf verbinden.
final class ScanReceiver: NSObject, ObservableObject, MCSessionDelegate, MCNearbyServiceAdvertiserDelegate {
    static let shared = ScanReceiver()
    static let serviceType = "regal-scan"

    @Published var lastEvent: ScanEvent?
    @Published var phoneName: String?

    private let peer = MCPeerID(displayName: Host.current().localizedName ?? String(localized: "Mac"))
    private lazy var session: MCSession = {
        let s = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        return s
    }()
    private var advertiser: MCNearbyServiceAdvertiser?
    private var pairCode = ""

    static func newPairCode() -> String { String(format: "%06d", Int.random(in: 0...999_999)) }

    func start(pairCode: String) {
        stop()
        self.pairCode = pairCode
        let adv = MCNearbyServiceAdvertiser(peer: peer, discoveryInfo: nil, serviceType: Self.serviceType)
        adv.delegate = self
        adv.startAdvertisingPeer()
        advertiser = adv
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        session.disconnect()
        DispatchQueue.main.async { self.phoneName = nil }
    }

    func reply(_ text: String) {
        guard !session.connectedPeers.isEmpty, let data = text.data(using: .utf8) else { return }
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    // MARK: Advertiser

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let offered = context.flatMap { String(data: $0, encoding: .utf8) }
        let ok = offered == pairCode && !pairCode.isEmpty
        invitationHandler(ok, ok ? session : nil)
    }

    // MARK: Session

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { self.phoneName = state == .connected ? peerID.displayName : nil }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let code = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !code.isEmpty, code.count < 40 else { return }
        DispatchQueue.main.async { self.lastEvent = ScanEvent(code: code) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID,
                 with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID,
                 at localURL: URL?, withError error: Error?) {}
}

/// Legt einen vom iPhone gescannten Code im Regal an (wie der Serien-Scan).
enum PhoneScan {
    @MainActor
    static func process(_ code: String, existing: [Item], context: ModelContext) async -> (Item?, String) {
        if let dupe = existing.first(where: { $0.isOwned && $0.barcode == code }) {
            return (nil, String(localized: "Schon im Regal: \(dupe.title)"))
        }
        let lookup = LookupService()
        guard let draft = await lookup.search(code, kind: nil).first else {
            let item = Item(title: String(localized: "Unbekannt (\(code))"), kind: .other)
            item.barcode = Item.normalizedBarcode(code)
            context.insert(item)
            try? context.save()
            return (item, String(localized: "Nicht gefunden – als Unbekannt angelegt"))
        }
        var cover: Data?
        if let url = draft.coverURL { cover = await lookup.coverData(from: url) }
        if cover == nil {
            cover = await CoverFinder().best(barcode: draft.barcode, query: "\(draft.title) \(draft.creator)", kind: draft.kind)
        }
        let item = Item.make(from: draft, kind: draft.kind, cover: cover)
        if item.title.isEmpty { item.title = String(localized: "Ohne Titel") }
        context.insert(item)
        EasterEggs.added(item)
        try? context.save()
        DonationPrompt.shared.registerScan()
        return (item, "✓ \(item.title)")
    }
}
