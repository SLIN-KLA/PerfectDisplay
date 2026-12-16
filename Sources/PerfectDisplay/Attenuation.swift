import CoreGraphics

// Atténuation logicielle : API publique CoreGraphics (CGGetDisplayTransferByTable / CGSetDisplayTransferByTable).
// On multiplie la table de gamma de l'écran par un facteur < 1 : l'image envoyée est plus sombre,
// mais le rétroéclairage ne change pas (pour ça, il faut le DDC/CI, que certains écrans ne gèrent pas).
//
// À savoir :
//   - macOS remet la table d'origine quand l'app quitte : l'atténuation ne dure que tant que PerfectDisplay tourne ;
//   - macOS peut aussi la remettre après une veille ou un changement de configuration : on la réapplique alors ;
//   - on part de la table actuelle (profil de couleur compris) au premier usage, pour ne pas fausser les couleurs.

@MainActor
enum Attenuation {
    private struct Table {
        let rouge: [CGGammaValue]
        let vert: [CGGammaValue]
        let bleu: [CGGammaValue]
    }

    /// Tables d'origine, relevées au premier usage pour chaque écran (avant toute atténuation de notre part).
    private static var origines: [CGDirectDisplayID: Table] = [:]

    /// Luminosité minimale de l'image à 0 % : jamais d'écran complètement noir.
    private static let minimum: CGGammaValue = 0.1

    /// Applique un pourcentage (100 = image d'origine). Renvoie false si macOS refuse.
    static func appliquer(_ ecran: CGDirectDisplayID, pourcentage: Int) -> Bool {
        guard let origine = origine(ecran) else { return false }
        let p = CGGammaValue(max(0, min(100, pourcentage))) / 100
        let facteur = minimum + (1 - minimum) * p
        return CGSetDisplayTransferByTable(ecran, UInt32(origine.rouge.count),
                                           origine.rouge.map { $0 * facteur },
                                           origine.vert.map { $0 * facteur },
                                           origine.bleu.map { $0 * facteur }) == .success
    }

    private static func origine(_ ecran: CGDirectDisplayID) -> Table? {
        if let table = origines[ecran] { return table }
        let capacite = CGDisplayGammaTableCapacity(ecran)
        guard capacite > 0 else { return nil }
        var rouge = [CGGammaValue](repeating: 0, count: Int(capacite))
        var vert = rouge
        var bleu = rouge
        var taille: UInt32 = 0
        guard CGGetDisplayTransferByTable(ecran, capacite, &rouge, &vert, &bleu, &taille) == .success,
              taille > 0 else { return nil }
        let n = Int(taille)
        let table = Table(rouge: Array(rouge.prefix(n)), vert: Array(vert.prefix(n)), bleu: Array(bleu.prefix(n)))
        origines[ecran] = table
        return table
    }
}
