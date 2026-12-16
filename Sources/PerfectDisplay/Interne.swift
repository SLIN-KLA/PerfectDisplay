import CoreGraphics
import Foundation

// ─────────────────────────────────────────────────────────────────────────────
// ⚠️ API PRIVÉE D'APPLE : RISQUE DE CASSE À CHAQUE MISE À JOUR DE macOS
//
// La luminosité de l'écran intégré passe par DisplayServices.framework, framework privé non
// documenté. DisplayServicesGetBrightness / DisplayServicesSetBrightness sont chargées à
// l'exécution (dlopen/dlsym) : si Apple les retire ou les renomme, l'app ne plante pas,
// le curseur affiche simplement « valeur non lue » et l'envoi échoue.
// Si la signature change sans changement de nom, le comportement devient imprévisible :
// à revérifier après chaque mise à jour majeure de macOS.
// ─────────────────────────────────────────────────────────────────────────────

private typealias FonctionLireLuminosite = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
private typealias FonctionEcrireLuminosite = @convention(c) (CGDirectDisplayID, Float) -> Int32

private struct DisplayServices {
    let lire: FonctionLireLuminosite
    let ecrire: FonctionEcrireLuminosite
}

private let displayServices: DisplayServices? = {
    let chemin = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
    guard let bibliotheque = dlopen(chemin, RTLD_LAZY),
          let lire = dlsym(bibliotheque, "DisplayServicesGetBrightness"),
          let ecrire = dlsym(bibliotheque, "DisplayServicesSetBrightness") else { return nil }
    return DisplayServices(lire: unsafeBitCast(lire, to: FonctionLireLuminosite.self),
                           ecrire: unsafeBitCast(ecrire, to: FonctionEcrireLuminosite.self))
}()

/// Luminosité matérielle de l'écran intégré, en pourcentage.
enum LuminositeInterne {
    /// nil si DisplayServices est absent ou refuse la lecture.
    static func lire(_ ecran: CGDirectDisplayID) -> Int? {
        guard let displayServices else { return nil }
        var valeur: Float = 0
        guard displayServices.lire(ecran, &valeur) == 0, (0...1).contains(valeur) else { return nil }
        return Int((valeur * 100).rounded())
    }

    /// Renvoie false si DisplayServices est absent ou refuse la valeur.
    static func ecrire(_ ecran: CGDirectDisplayID, pourcentage: Int) -> Bool {
        guard let displayServices else { return false }
        return displayServices.ecrire(ecran, Float(max(0, min(100, pourcentage))) / 100) == 0
    }
}
