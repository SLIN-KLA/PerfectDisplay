import CoreGraphics

// Résolutions : uniquement des API publiques de CoreGraphics
// (CGDisplayCopyAllDisplayModes, CGConfigureDisplayWithDisplayMode).
// On ne crée aucune résolution : on liste celles que macOS connaît déjà pour l'écran,
// y compris celles ajoutées par un fichier de surcharge système dans /Library/Displays.

/// Une résolution proposée à l'utilisateur : taille apparente (« ressemble à ») + HiDPI ou non.
struct Resolution: Identifiable {
    let mode: CGDisplayMode

    var largeur: Int { mode.width }
    var hauteur: Int { mode.height }
    /// HiDPI : l'image est calculée en double densité, le texte reste net.
    var hiDPI: Bool { mode.pixelWidth > mode.width }
    var id: String { "\(largeur)x\(hauteur)\(hiDPI ? "-hidpi" : "")" }
    var libelle: String { "\(largeur) x \(hauteur)" + (hiDPI ? " HiDPI" : "") }
    fileprivate var format: Double { Double(largeur) / Double(hauteur) }
}

enum Resolutions {
    /// Résolutions de l'écran, une par taille apparente (la version HiDPI quand elle existe),
    /// triées de la plus petite à la plus grande.
    /// `memeFormat` : même rapport largeur/hauteur que la dalle (pour le curseur) ;
    /// `autresFormats` : le reste (4:3, 16:9 sur une dalle 16:10…).
    static func lister(_ ecran: CGDirectDisplayID) -> (memeFormat: [Resolution], autresFormats: [Resolution]) {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(ecran, options) as? [CGDisplayMode] else { return ([], []) }
        let utilisables = modes.filter { $0.isUsableForDesktopGUI() }
        let frequenceActuelle = CGDisplayCopyDisplayMode(ecran)?.refreshRate ?? 0

        // Une entrée par taille apparente : HiDPI d'abord, puis même fréquence que l'actuelle, puis la plus haute.
        let groupes = Dictionary(grouping: utilisables) { "\($0.width)x\($0.height)" }
        let choisies: [Resolution] = groupes.values.compactMap { groupe in
            let hiDPI = groupe.filter { $0.pixelWidth > $0.width }
            let candidats = hiDPI.isEmpty ? groupe : hiDPI
            let mode = candidats.first { $0.refreshRate == frequenceActuelle }
                ?? candidats.max { $0.refreshRate < $1.refreshRate }
            return mode.map(Resolution.init)
        }
        .sorted { ($0.largeur, $0.hauteur) < ($1.largeur, $1.hauteur) }

        // Format de la dalle : celui du mode non HiDPI qui a le plus de pixels (la définition native).
        guard let native = utilisables.filter({ $0.pixelWidth == $0.width })
            .max(by: { $0.width * $0.height < $1.width * $1.height }) else { return (choisies, []) }
        let formatNatif = Double(native.width) / Double(native.height)
        let memeFormat = choisies.filter { abs($0.format - formatNatif) < 0.01 }
        let autres = choisies.filter { abs($0.format - formatNatif) >= 0.01 }
        return (memeFormat, autres)
    }

    /// Identifiant (taille + HiDPI) de la résolution affichée en ce moment.
    static func actuelle(_ ecran: CGDirectDisplayID) -> Resolution? {
        CGDisplayCopyDisplayMode(ecran).map(Resolution.init)
    }

    /// Change la résolution de façon durable (gardée après redémarrage, comme dans Réglages Système).
    static func appliquer(_ resolution: Resolution, a ecran: CGDirectDisplayID) -> Bool {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        guard CGConfigureDisplayWithDisplayMode(configuration, ecran, resolution.mode, nil) == .success else {
            CGCancelDisplayConfiguration(configuration)
            return false
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
    }
}
