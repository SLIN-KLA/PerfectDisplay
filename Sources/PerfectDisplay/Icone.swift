import AppKit

/// Symbole de la barre des menus : le logo « Duo » en monochrome.
/// Image « modèle » (template) : macOS la teinte lui-même en clair, sombre ou surligné.
enum IconeBarreMenus {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            func arrondi(_ x: CGFloat, _ y: CGFloat, _ l: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: l, height: h), xRadius: r, yRadius: r)
            }
            NSColor.black.set()

            // Écran de derrière : contour seul.
            let derriere = arrondi(1.75, 2.75, 8.5, 6.5, 1.8)
            derriere.lineWidth = 1.5
            derriere.stroke()

            // Détourage autour de l'écran de devant, pour bien séparer les deux formes.
            NSGraphicsContext.current?.compositingOperation = .clear
            arrondi(4.6, 4.6, 13.4, 10.6, 2.8).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver

            // Écran de devant plein, avec son pied.
            arrondi(6, 6, 11, 8, 1.8).fill()
            NSBezierPath(rect: NSRect(x: 10.75, y: 14, width: 1.5, height: 1.8)).fill()
            arrondi(8.5, 15.6, 6, 1.4, 0.7).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "PerfectDisplay"
        return image
    }()
}
