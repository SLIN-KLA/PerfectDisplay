import CoreGraphics

/// Recopie (miroir) : l'écran principal est affiché à l'identique sur tous les autres.
/// API publique CoreGraphics (CGConfigureDisplayMirrorOfDisplay), comme Réglages Système.
enum Recopie {
    /// Tous les écrans branchés, y compris ceux qui recopient déjà (absents de NSScreen.screens).
    static func ecransBranches() -> [CGDirectDisplayID] {
        var nombre: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &nombre) == .success, nombre > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(nombre))
        guard CGGetOnlineDisplayList(nombre, &ids, &nombre) == .success else { return [] }
        return Array(ids.prefix(Int(nombre)))
    }

    static var estActive: Bool {
        ecransBranches().contains { CGDisplayMirrorsDisplay($0) != kCGNullDirectDisplay }
    }

    /// Active ou coupe la recopie de l'écran principal sur tous les autres. Renvoie false si macOS refuse.
    static func regler(_ activer: Bool) -> Bool {
        let principal = CGMainDisplayID()
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success, let configuration else { return false }
        for ecran in ecransBranches() where ecran != principal {
            let source = activer ? principal : kCGNullDirectDisplay
            guard CGConfigureDisplayMirrorOfDisplay(configuration, ecran, source) == .success else {
                CGCancelDisplayConfiguration(configuration)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
    }
}
