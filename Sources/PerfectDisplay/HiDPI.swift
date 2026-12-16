import AppKit

// Résolutions HiDPI supplémentaires pour un écran externe, via un fichier de surcharge système :
//   /Library/Displays/Contents/Resources/Overrides/DisplayVendorID-<hex>/DisplayProductID-<hex>
// C'est un mécanisme de macOS (Apple en livre lui-même dans /System/Library/Displays/…), pas une API
// privée, mais il n'est pas documenté : Apple peut changer sa façon de le lire.
//
// Format d'une entrée de « scale-resolutions » (repris des fichiers fournis par Apple) :
// largeur et hauteur en pixels réels (UInt32 gros-boutiste), puis deux drapeaux. macOS en tire une
// résolution HiDPI qui « ressemble à » la moitié. Drapeaux : 0x1 / 0x200000 jusqu'à la définition native,
// 0x9 / 0xA00000 au-delà (mêmes valeurs que les fichiers d'Apple).
//
// ⚠️ ÉTAT AU 16/12/2026 : sur MacBook Pro Apple Silicon + ARZOPA, le fichier généré ici a RÉDUIT la liste
// (9 résolutions dont 3 HiDPI au lieu de 137) : macOS n'interprète pas ces drapeaux comme prévu pour un
// écran externe. L'installation est donc retirée du menu ; seule la restauration de la sauvegarde reste
// proposée. Le format est à revoir avant de réactiver `installer`.
//
// L'écriture dans /Library demande le mot de passe administrateur (fenêtre standard de macOS).
// Le fichier précédent est sauvegardé avant d'être remplacé, et peut être restauré depuis le menu.

enum ResolutionsHiDPI {
    enum Resultat {
        case installe
        case restaure
        case annule
        case echec(String)
    }

    private static let racine = "/Library/Displays/Contents/Resources/Overrides"

    private static func dossier(_ ecran: CGDirectDisplayID) -> String {
        "\(racine)/DisplayVendorID-\(String(CGDisplayVendorNumber(ecran), radix: 16))"
    }

    private static func fichier(_ ecran: CGDirectDisplayID) -> String {
        "\(dossier(ecran))/DisplayProductID-\(String(CGDisplayModelNumber(ecran), radix: 16))"
    }

    private static func sauvegarde(_ ecran: CGDirectDisplayID) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("PerfectDisplay/Sauvegardes", isDirectory: true)
            .appendingPathComponent("DisplayVendorID-\(String(CGDisplayVendorNumber(ecran), radix: 16))-"
                                    + "DisplayProductID-\(String(CGDisplayModelNumber(ecran), radix: 16)).plist")
    }

    static func possible(_ ecran: CGDirectDisplayID) -> Bool {
        CGDisplayIsBuiltin(ecran) == 0 && CGDisplayVendorNumber(ecran) != 0 && CGDisplayModelNumber(ecran) != 0
    }

    static func sauvegardeExiste(_ ecran: CGDirectDisplayID) -> Bool {
        FileManager.default.fileExists(atPath: sauvegarde(ecran).path)
    }

    /// Une sauvegarde existe et diffère du fichier en place : la restauration a un sens.
    static func restaurationUtile(_ ecran: CGDirectDisplayID) -> Bool {
        guard let copie = try? Data(contentsOf: sauvegarde(ecran)) else { return false }
        return (try? Data(contentsOf: URL(fileURLWithPath: fichier(ecran)))) != copie
    }

    /// Définition native de la dalle : le plus grand mode non HiDPI.
    private static func definitionNative(_ ecran: CGDirectDisplayID) -> (Int, Int)? {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(ecran, options) as? [CGDisplayMode]) ?? []
        return modes.filter { $0.pixelWidth == $0.width }
            .max { $0.width * $0.height < $1.width * $1.height }
            .map { ($0.width, $0.height) }
    }

    /// Tailles apparentes (« ressemble à ») au format de la dalle, de 40 % à 100 % de la largeur native,
    /// par pas réguliers pour que la hauteur tombe juste.
    static func taillesApparentes(_ ecran: CGDirectDisplayID) -> [(Int, Int)] {
        guard let (largeurNative, hauteurNative) = definitionNative(ecran) else { return [] }
        func pgcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : pgcd(b, a % b) }
        let d = pgcd(largeurNative, hauteurNative)
        let (rl, rh) = (largeurNative / d, hauteurNative / d)
        let multiple = max(1, Int((16.0 / Double(rl)).rounded(.up)))
        let pas = rl * multiple
        let debut = Int((Double(largeurNative) * 0.4 / Double(pas)).rounded(.up)) * pas
        return stride(from: debut, through: largeurNative, by: pas).map { ($0, $0 / rl * rh) }
    }

    private static func contenu(_ ecran: CGDirectDisplayID) throws -> Data {
        guard let (largeurNative, _) = definitionNative(ecran) else {
            throw NSError(domain: "PerfectDisplay", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "définition native inconnue"])
        }
        let entrees: [Data] = taillesApparentes(ecran).map { largeur, hauteur in
            let (pl, ph) = (largeur * 2, hauteur * 2)
            let drapeaux: (UInt32, UInt32) = pl <= largeurNative ? (0x1, 0x20_0000) : (0x9, 0xA0_0000)
            var octets = Data()
            for valeur in [UInt32(pl), UInt32(ph), drapeaux.0, drapeaux.1] {
                withUnsafeBytes(of: valeur.bigEndian) { octets.append(contentsOf: $0) }
            }
            return octets
        }
        let plist: [String: Any] = [
            "DisplayVendorID": Int(CGDisplayVendorNumber(ecran)),
            "DisplayProductID": Int(CGDisplayModelNumber(ecran)),
            "scale-resolutions": entrees,
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    /// Écrit le fichier de surcharge (après sauvegarde de l'éventuel fichier existant).
    static func installer(_ ecran: CGDirectDisplayID, nom: String) -> Resultat {
        do {
            let cible = fichier(ecran)
            let copie = sauvegarde(ecran)
            if FileManager.default.fileExists(atPath: cible), !FileManager.default.fileExists(atPath: copie.path) {
                try FileManager.default.createDirectory(at: copie.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try FileManager.default.copyItem(atPath: cible, toPath: copie.path)
            }
            let temporaire = FileManager.default.temporaryDirectory
                .appendingPathComponent("PerfectDisplay-\(UUID().uuidString).plist")
            try contenu(ecran).write(to: temporaire)
            defer { try? FileManager.default.removeItem(at: temporaire) }
            return copierEnAdministrateur(temporaire.path, vers: cible,
                                          raison: "PerfectDisplay veut installer des résolutions HiDPI pour « \(nom) ».",
                                          succes: .installe)
        } catch {
            return .echec(error.localizedDescription)
        }
    }

    /// Remet le fichier sauvegardé avant la première installation.
    static func restaurer(_ ecran: CGDirectDisplayID, nom: String) -> Resultat {
        copierEnAdministrateur(sauvegarde(ecran).path, vers: fichier(ecran),
                               raison: "PerfectDisplay veut restaurer les résolutions précédentes de « \(nom) ».",
                               succes: .restaure)
    }

    private static func copierEnAdministrateur(_ source: String, vers cible: String, raison: String,
                                               succes: Resultat) -> Resultat {
        func entreGuillemets(_ texte: String) -> String { "'" + texte.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let dossierCible = (cible as NSString).deletingLastPathComponent
        let commande = "mkdir -p \(entreGuillemets(dossierCible)) && cp \(entreGuillemets(source)) \(entreGuillemets(cible))"
            + " && chown root:wheel \(entreGuillemets(cible)) && chmod 644 \(entreGuillemets(cible))"
        func pourAppleScript(_ texte: String) -> String {
            texte.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        let script = "do shell script \"\(pourAppleScript(commande))\" with prompt \"\(pourAppleScript(raison))\""
            + " with administrator privileges"
        var erreur: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&erreur)
        guard let erreur else { return succes }
        if (erreur[NSAppleScript.errorNumber] as? Int) == -128 { return .annule }
        return .echec(erreur[NSAppleScript.errorMessage] as? String ?? "erreur inconnue")
    }
}
