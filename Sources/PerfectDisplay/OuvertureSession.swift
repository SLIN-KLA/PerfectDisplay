import Foundation
import ServiceManagement

/// Lancement automatique à l'ouverture de session (API publique SMAppService, macOS 13+).
/// Ne fonctionne que pour PerfectDisplay.app, pas pour le binaire lancé par `swift run`.
@MainActor
final class OuvertureSession: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var message: String?
    let disponible = Bundle.main.bundleURL.pathExtension == "app"

    private let cleConfiguree = "ouvertureSessionConfiguree"

    init() {
        guard disponible else { return }
        // Premier lancement de l'app : on active l'ouverture de session ; l'interrupteur du menu permet de la couper.
        if !UserDefaults.standard.bool(forKey: cleConfiguree) {
            UserDefaults.standard.set(true, forKey: cleConfiguree)
            regler(true)
        } else {
            actualiser()
        }
    }

    func regler(_ activer: Bool) {
        do {
            if activer {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            message = nil
        } catch {
            message = "Impossible de modifier l'ouverture de session (\(error.localizedDescription))"
        }
        actualiser()
    }

    private func actualiser() {
        switch SMAppService.mainApp.status {
        case .enabled:
            active = true
        case .requiresApproval:
            active = false
            message = "À autoriser dans Réglages Système > Général > Ouverture"
        default:
            active = false
        }
    }
}
