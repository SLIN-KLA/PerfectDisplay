import CoreGraphics
import Foundation
import IOKit

// ─────────────────────────────────────────────────────────────────────────────
// ⚠️ API PRIVÉES D'APPLE : RISQUE DE CASSE À CHAQUE MISE À JOUR DE macOS
//
// Ce fichier utilise des fonctions non documentées :
//   - IOAVServiceCreateWithService / IOAVServiceWriteI2C / IOAVServiceReadI2C (IOKit, Apple Silicon)
//   - CoreDisplay_DisplayCreateInfoDictionary (CoreDisplay, chargée dynamiquement)
// et s'appuie sur la forme de l'IORegistry (classes IOMobileFramebufferShim / AppleCLCD2,
// DCPAVServiceProxy, propriétés « Location » et « DisplayAttributes »).
// Apple peut renommer, modifier ou retirer tout cela sans prévenir. Si le DDC cesse de marcher
// après une mise à jour, c'est ici qu'il faut regarder en premier.
//
// Inspiration : MonitorControl (https://github.com/MonitorControl/MonitorControl), licence MIT,
// © les contributeurs de MonitorControl. Aucun code n'est copié ; les idées reprises sont :
//   - parcourir l'IORegistry dans l'ordre de l'arbre et rattacher chaque DCPAVServiceProxy
//     au framebuffer qui le précède ;
//   - retrouver le CGDirectDisplayID en comparant IODisplayLocation (CoreDisplay) et les
//     attributs produit (fabricant, modèle, numéro de série) ;
//   - le format des trames DDC/CI (adresse 0x37, sous-adresse 0x51, somme de contrôle XOR).
// ─────────────────────────────────────────────────────────────────────────────

@_silgen_name("IOAVServiceCreateWithService")
private func IOAVServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOAVServiceWriteI2C")
private func IOAVServiceWriteI2C(_ service: CFTypeRef, _ chipAddress: UInt32, _ dataAddress: UInt32,
                                 _ buffer: UnsafeMutableRawPointer, _ size: UInt32) -> IOReturn

@_silgen_name("IOAVServiceReadI2C")
private func IOAVServiceReadI2C(_ service: CFTypeRef, _ chipAddress: UInt32, _ offset: UInt32,
                                _ buffer: UnsafeMutableRawPointer, _ size: UInt32) -> IOReturn

private typealias FonctionInfoEcran = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?

/// CoreDisplay_DisplayCreateInfoDictionary, chargée à l'exécution. nil si elle a disparu.
private let infoEcranCoreDisplay: FonctionInfoEcran? = {
    guard let bibliotheque = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
          let symbole = dlsym(bibliotheque, "CoreDisplay_DisplayCreateInfoDictionary") else { return nil }
    return unsafeBitCast(symbole, to: FonctionInfoEcran.self)
}()

enum CommandeDDC: UInt8 {
    case luminosite = 0x10
    case volume = 0x62
}

/// Adresse I2C du moniteur pour le DDC/CI, et sous-adresse des commandes.
private let adresseDDC: UInt32 = 0x37
private let sousAdresseDDC: UInt32 = 0x51

/// Canal DDC vers un écran externe précis.
/// Les appels sont bloquants : à faire hors du fil principal, un à la fois (voir `fileDDC`).
final class CibleDDC: @unchecked Sendable {
    fileprivate let service: CFTypeRef
    /// Valeur maximale annoncée par l'écran pour chaque code VCP (100 par défaut).
    fileprivate var maxima: [UInt8: UInt16] = [:]

    fileprivate init(service: CFTypeRef) {
        self.service = service
    }

    /// Envoie un pourcentage (0 à 100). Renvoie false si l'envoi échoue.
    func ecrire(_ commande: CommandeDDC, pourcentage: Int) -> Bool {
        let maximum = Int(maxima[commande.rawValue] ?? 100)
        let valeur = UInt16(max(0, min(100, pourcentage)) * maximum / 100)
        var paquet: [UInt8] = [0x84, 0x03, commande.rawValue, UInt8(valeur >> 8), UInt8(valeur & 0xFF)]
        paquet.append(sommeControle(paquet))

        var resultat: IOReturn = -1
        // Envoi doublé : certains écrans ignorent la première trame.
        for _ in 0..<2 {
            usleep(10_000)
            resultat = paquet.withUnsafeMutableBytes {
                IOAVServiceWriteI2C(service, adresseDDC, sousAdresseDDC, $0.baseAddress!, UInt32($0.count))
            }
        }
        return resultat == KERN_SUCCESS
    }

    enum Lecture {
        case valeur(Int)   // pourcentage 0 à 100
        case nonGere       // l'écran a répondu qu'il ne gère pas ce code VCP
        case echec         // pas de réponse exploitable
    }

    /// Lit la valeur actuelle en % (et retient le maximum annoncé par l'écran).
    func lire(_ commande: CommandeDDC) -> Lecture {
        // Requête « Get VCP Feature » : 0x82 (longueur 2), 0x01, code VCP, somme de contrôle.
        var demande: [UInt8] = [0x82, 0x01, commande.rawValue]
        demande.append(sommeControle(demande))

        for _ in 0..<3 {
            usleep(10_000)
            let envoi = demande.withUnsafeMutableBytes {
                IOAVServiceWriteI2C(service, adresseDDC, sousAdresseDDC, $0.baseAddress!, UInt32($0.count))
            }
            guard envoi == KERN_SUCCESS else { continue }
            usleep(50_000) // le moniteur a besoin d'environ 40 ms pour préparer sa réponse

            var reponse = [UInt8](repeating: 0, count: 11)
            let lecture = reponse.withUnsafeMutableBytes {
                IOAVServiceReadI2C(service, adresseDDC, 0, $0.baseAddress!, UInt32($0.count))
            }
            guard lecture == KERN_SUCCESS else { continue }
            switch decoder(reponse, commande) {
            case .ok(let maximum, let actuelle):
                maxima[commande.rawValue] = maximum
                return .valeur(Int((Double(min(actuelle, maximum)) * 100 / Double(maximum)).rounded()))
            case .nonGere:
                return .nonGere
            case .invalide:
                continue
            }
        }
        return .echec
    }

    private enum Reponse {
        case ok(maximum: UInt16, actuelle: UInt16)
        case nonGere
        case invalide
    }

    /// Réponse attendue (11 octets) : 0x6E, 0x88, 0x02, résultat (0 = OK, 1 = non géré), code VCP,
    /// type, max (2 octets), valeur (2 octets), somme de contrôle (XOR depuis 0x50).
    private func decoder(_ r: [UInt8], _ commande: CommandeDDC) -> Reponse {
        guard r.count == 11, r[1] == 0x88, r[2] == 0x02, r[4] == commande.rawValue,
              r.dropLast().reduce(UInt8(0x50), ^) == r[10] else { return .invalide }
        if r[3] == 0x01 { return .nonGere }
        guard r[3] == 0x00 else { return .invalide }
        let maximum = UInt16(r[6]) << 8 | UInt16(r[7])
        let actuelle = UInt16(r[8]) << 8 | UInt16(r[9])
        return maximum > 0 ? .ok(maximum: maximum, actuelle: actuelle) : .invalide
    }

    fileprivate func sommeControle(_ octets: [UInt8]) -> UInt8 {
        octets.reduce(UInt8(0x6E) ^ UInt8(sousAdresseDDC), ^)
    }
}

/// File unique pour tous les échanges DDC : un seul échange à la fois sur le bus I2C.
let fileDDC = DispatchQueue(label: "PerfectDisplay.ddc", qos: .userInitiated)

// MARK: - Association service DDC ↔ CGDirectDisplayID

/// Framebuffer rencontré dans l'IORegistry, avec ce qui permet de le relier à un CGDirectDisplayID.
private struct Framebuffer {
    let chemin: String
    let fabricant: UInt32?
    let modele: UInt32?
    let serie: UInt32?
}

private func proprieteRegistre(_ entree: io_registry_entry_t, _ cle: String) -> Any? {
    IORegistryEntryCreateCFProperty(entree, cle as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

private func lireFramebuffer(_ entree: io_registry_entry_t) -> Framebuffer {
    var tampon = [CChar](repeating: 0, count: 512)
    let chemin = IORegistryEntryGetPath(entree, kIOServicePlane, &tampon) == KERN_SUCCESS
        ? String(cString: tampon) : ""
    let attributs = proprieteRegistre(entree, "DisplayAttributes") as? [String: Any]
    let produit = attributs?["ProductAttributes"] as? [String: Any]
    return Framebuffer(chemin: chemin,
                       fabricant: (produit?["LegacyManufacturerID"] as? NSNumber)?.uint32Value,
                       modele: (produit?["ProductID"] as? NSNumber)?.uint32Value,
                       serie: (produit?["SerialNumber"] as? NSNumber)?.uint32Value)
}

/// Parcourt l'IORegistry et renvoie chaque service DDC externe avec le framebuffer qui le précède.
private func servicesExternes() -> [(Framebuffer, CibleDDC)] {
    var iterateur = io_iterator_t()
    guard IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane,
                                   IOOptionBits(kIORegistryIterateRecursively), &iterateur) == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(iterateur) }

    var resultat: [(Framebuffer, CibleDDC)] = []
    var dernierFramebuffer: Framebuffer?
    var entree = IOIteratorNext(iterateur)
    while entree != 0 {
        defer {
            IOObjectRelease(entree)
            entree = IOIteratorNext(iterateur)
        }
        let classe = IOObjectCopyClass(entree)?.takeRetainedValue() as String? ?? ""
        switch classe {
        case "IOMobileFramebufferShim", "AppleCLCD2":
            dernierFramebuffer = lireFramebuffer(entree)
        case "DCPAVServiceProxy":
            guard let framebuffer = dernierFramebuffer,
                  proprieteRegistre(entree, "Location") as? String == "External",
                  let av = IOAVServiceCreateWithService(kCFAllocatorDefault, entree)?.takeRetainedValue()
            else { continue }
            resultat.append((framebuffer, CibleDDC(service: av)))
            dernierFramebuffer = nil
        default:
            break
        }
    }
    return resultat
}

/// Plus le score est haut, plus on est sûr que le framebuffer correspond à l'écran.
private func score(_ framebuffer: Framebuffer, _ ecran: CGDirectDisplayID) -> Int {
    var total = 0
    if let info = infoEcranCoreDisplay?(ecran)?.takeRetainedValue() as? [String: Any],
       let lieu = info["IODisplayLocation"] as? String, !lieu.isEmpty, lieu == framebuffer.chemin {
        total += 100
    }
    if framebuffer.fabricant == CGDisplayVendorNumber(ecran) { total += 10 }
    if framebuffer.modele == CGDisplayModelNumber(ecran) { total += 10 }
    if let serie = framebuffer.serie, serie != 0, serie == CGDisplaySerialNumber(ecran) { total += 10 }
    return total
}

/// Associe chaque écran externe de la liste à son propre service DDC.
/// Un écran sans correspondance sûre n'a pas de cible (plutôt que de piloter le mauvais écran).
func associerCiblesDDC(_ ecrans: [CGDirectDisplayID]) -> [CGDirectDisplayID: CibleDDC] {
    let externes = ecrans.filter { CGDisplayIsBuiltin($0) == 0 }
    var restants = servicesExternes()
    var associations: [CGDirectDisplayID: CibleDDC] = [:]

    // Paires triées du plus sûr au moins sûr ; il faut au moins fabricant + modèle (20) ou le chemin.
    var paires: [(score: Int, ecran: CGDirectDisplayID, indice: Int)] = []
    for ecran in externes {
        for (indice, (framebuffer, _)) in restants.enumerated() {
            let s = score(framebuffer, ecran)
            if s >= 20 { paires.append((s, ecran, indice)) }
        }
    }
    var indicesPris = Set<Int>()
    for paire in paires.sorted(by: { $0.score > $1.score })
    where associations[paire.ecran] == nil && !indicesPris.contains(paire.indice) {
        associations[paire.ecran] = restants[paire.indice].1
        indicesPris.insert(paire.indice)
    }
    restants = restants.enumerated().filter { !indicesPris.contains($0.offset) }.map(\.element)

    // Repli : un seul écran externe et un seul service non associés, sans attributs exploitables.
    let sansCible = externes.filter { associations[$0] == nil }
    if sansCible.count == 1, restants.count == 1 {
        associations[sansCible[0]] = restants[0].1
    }
    return associations
}
