// Dessine l'icône « Duo » de PerfectDisplay et produit Ressources/AppIcon.icns.
// Usage : swift Ressources/fabriquer-icone.swift   (depuis la racine du projet)
// Logo original : deux écrans qui se chevauchent sur un carré arrondi crème.
import AppKit

/// Coordonnées du dessin d'origine : carré de 116 unités, origine en haut à gauche.
private let unites: CGFloat = 116

private func couleur(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

private let creme = couleur(0xF4F1EA)
private let corail = couleur(0xFB7185)
private let indigo = couleur(0x4F46E5)

private func dessiner(taille: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: taille, pixelsHigh: taille, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let contexte = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = contexte
    let cg = contexte.cgContext
    let s = CGFloat(taille)

    // Grille macOS : le corps de l'icône occupe 824/1024 de la toile, centré.
    let marge = s * 100 / 1024
    let corps = s - 2 * marge
    let k = corps / unites
    cg.translateBy(x: marge, y: s - marge)
    cg.scaleBy(x: 1, y: -1) // origine en haut à gauche, comme le dessin d'origine

    func rect(_ x: CGFloat, _ y: CGFloat, _ l: CGFloat, _ h: CGFloat, rayon: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x * k, y: y * k, width: l * k, height: h * k),
                     xRadius: rayon * k, yRadius: rayon * k)
    }

    // Fond avec une ombre légère (absente aux toutes petites tailles, où elle salit le dessin).
    NSGraphicsContext.saveGraphicsState()
    if taille >= 64 {
        let ombre = NSShadow()
        ombre.shadowColor = NSColor.black.withAlphaComponent(0.28)
        ombre.shadowOffset = NSSize(width: 0, height: 4 * k / 7)
        ombre.shadowBlurRadius = 3 * k
        ombre.set()
    }
    creme.setFill()
    rect(0, 0, 116, 116, rayon: 26).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Écran de derrière, puis écran de devant détouré d'un liseré crème.
    corail.setFill()
    rect(20, 24, 58, 42, rayon: 7).fill()
    creme.setFill()
    rect(35.5, 39.5, 67, 49, rayon: 9.5).fill()
    indigo.setFill()
    rect(38, 42, 62, 44, rayon: 7).fill()
    // Pied
    rect(64, 88, 10, 8, rayon: 0).fill()
    rect(54, 95, 30, 4, rayon: 2).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let dossier = URL(fileURLWithPath: "Ressources/AppIcon.iconset")
try? FileManager.default.removeItem(at: dossier)
try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for echelle in [1, 2] {
        let nom = echelle == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let png = dessiner(taille: base * echelle).representation(using: .png, properties: [:])!
        try png.write(to: dossier.appendingPathComponent(nom))
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", dossier.path, "-o", "Ressources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: dossier)
print(iconutil.terminationStatus == 0 ? "Ressources/AppIcon.icns créé" : "échec d'iconutil")
