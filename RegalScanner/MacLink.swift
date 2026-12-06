import Foundation
import MultipeerConnectivity
import UIKit

/// Verbindet das iPhone mit Regal auf dem Mac und schickt gescannte Codes hinüber.
final class MacLink: NSObject, ObservableObject, MCSessionDelegate, MCNearbyServiceBrowserDelegate {
    @Published var status = String(localized: "Nicht verbunden")
    @Published var connected = false
    @Published var feedback = ""

    private let peer = MCPeerID(displayName: UIDevice.current.name)
    private lazy var session: MCSession = {
        let s = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        s.delegate = self
        return s
    }()
    private var browser: MCNearbyServiceBrowser?
    private var pairCode = ""
    private var lastCode = ""
    private var lastAt = Date.distantPast

    func connect(pairCode: String) {
        disconnect()
        self.pairCode = pairCode
        status = String(localized: "Suche Mac …")
        let b = MCNearbyServiceBrowser(peer: peer, serviceType: "regal-scan")
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
    }

    func disconnect() {
        browser?.stopBrowsingForPeers()
        browser = nil
        session.disconnect()
        connected = false
        status = String(localized: "Nicht verbunden")
    }

    func send(_ code: String) {
        // gleicher Code nicht mehrfach hintereinander
        guard code != lastCode || Date.now.timeIntervalSince(lastAt) > 4,
              connected, let data = code.data(using: .utf8) else { return }
        lastCode = code; lastAt = .now
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
        feedback = String(localized: "Gesendet: \(code)")
    }

    // MARK: Browser

    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        browser.invitePeer(peerID, to: session, withContext: pairCode.data(using: .utf8), timeout: 20)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        DispatchQueue.main.async { self.status = String(localized: "Fehler: \(error.localizedDescription)") }
    }

    // MARK: Session

    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            switch state {
            case .connected: self.connected = true; self.status = String(localized: "Verbunden mit \(peerID.displayName)")
            case .connecting: self.status = String(localized: "Verbinde …")
            case .notConnected:
                self.connected = false
                if self.browser != nil { self.status = String(localized: "Suche Mac … (Code und Einstellung am Mac prüfen)") }
            @unknown default: break
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        let text = String(data: data, encoding: .utf8) ?? ""
        DispatchQueue.main.async { self.feedback = text }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID,
                 with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID,
                 at localURL: URL?, withError error: Error?) {}
}
