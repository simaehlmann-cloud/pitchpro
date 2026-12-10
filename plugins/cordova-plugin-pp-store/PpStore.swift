/*
 * PpStore - Vollversion von PitchPro (iOS) ueber StoreKit 2.
 *
 *   status   -> { purchased, originalAppVersion, environment }
 *               purchased: der In-App-Kauf "Vollversion" ist aktiv
 *               originalAppVersion: Build-Nummer (CFBundleVersion), mit der
 *               die App urspruenglich geladen wurde. Daran erkennt index.html
 *               die Kaeufer aus der Zeit, als PitchPro 0,99 € gekostet hat.
 *               In Sandbox/TestFlight liefert Apple hier immer "1.0".
 *   price    -> { price }  Preis in Landeswaehrung, z. B. "0,99 €"
 *   buy      -> { purchased } | { cancelled } | { pending }
 *   restore  -> wie status, nach AppStore.sync() (Apple-ID-Abfrage moeglich)
 *
 * Kein Server: StoreKit prueft die Signaturen selbst auf dem Geraet.
 */
import Foundation
import StoreKit
#if canImport(Cordova)
import Cordova
#endif

@objc(PpStore)
class PpStore: CDVPlugin {
    static let productId = "de.pitchpro.app.vollversion"
    private var updatesTask: Task<Void, Never>?

    override func pluginInitialize() {
        super.pluginInitialize()
        // Kaeufe, die ausserhalb eines Kaufvorgangs eintreffen (z. B. "Kaufen
        // anfragen" in der Familie, auf anderem Geraet gekauft), abschliessen.
        updatesTask = Task.detached {
            for await res in Transaction.updates {
                if case .verified(let tx) = res { await tx.finish() }
            }
        }
    }

    deinit { updatesTask?.cancel() }

    private func send(_ command: CDVInvokedUrlCommand, _ dict: [String: Any], ok: Bool = true) {
        let r = CDVPluginResult(status: ok ? .ok : .error, messageAs: dict)
        DispatchQueue.main.async {
            self.commandDelegate.send(r, callbackId: command.callbackId)
        }
    }

    private func entitled() async -> Bool {
        for await res in Transaction.currentEntitlements {
            if case .verified(let tx) = res, tx.productID == PpStore.productId, tx.revocationDate == nil {
                return true
            }
        }
        return false
    }

    private func statusDict() async -> [String: Any] {
        var out: [String: Any] = ["purchased": await entitled()]
        do {
            let res = try await AppTransaction.shared
            switch res {
            case .verified(let at):
                out["originalAppVersion"] = at.originalAppVersion
                out["environment"] = at.environment.rawValue
            case .unverified(_, _):
                out["unverified"] = true
            }
        } catch {
            out["appTxError"] = error.localizedDescription
        }
        return out
    }

    @objc(status:)
    func status(_ command: CDVInvokedUrlCommand) {
        Task {
            let d = await self.statusDict()
            self.send(command, d)
        }
    }

    @objc(price:)
    func price(_ command: CDVInvokedUrlCommand) {
        Task {
            do {
                if let p = try await Product.products(for: [PpStore.productId]).first {
                    self.send(command, ["price": p.displayPrice])
                } else {
                    self.send(command, ["error": "product"], ok: false)
                }
            } catch {
                self.send(command, ["error": error.localizedDescription], ok: false)
            }
        }
    }

    @objc(buy:)
    func buy(_ command: CDVInvokedUrlCommand) {
        Task {
            do {
                guard let p = try await Product.products(for: [PpStore.productId]).first else {
                    self.send(command, ["error": "product"], ok: false)
                    return
                }
                let result = try await p.purchase()
                switch result {
                case .success(let v):
                    switch v {
                    case .verified(let tx):
                        await tx.finish()
                        self.send(command, ["purchased": true])
                    case .unverified(_, _):
                        self.send(command, ["error": "unverified"], ok: false)
                    }
                case .userCancelled:
                    self.send(command, ["cancelled": true])
                case .pending:
                    self.send(command, ["pending": true])
                @unknown default:
                    self.send(command, ["cancelled": true])
                }
            } catch {
                self.send(command, ["error": error.localizedDescription], ok: false)
            }
        }
    }

    @objc(restore:)
    func restore(_ command: CDVInvokedUrlCommand) {
        Task {
            do { try await AppStore.sync() } catch { /* abgebrochen: trotzdem Stand melden */ }
            let d = await self.statusDict()
            self.send(command, d)
        }
    }
}
