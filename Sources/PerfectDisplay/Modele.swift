import AppKit
import Combine

/// Un écran tel qu'affiché dans le menu : identité + réglages en cours.
@MainActor
final class ModeleEcran: ObservableObject, Identifiable {
    let id: CGDirectDisplayID
    let nom: String
    let estIntegre: Bool
    let estPrincipal: Bool
    let largeur: Int
    let hauteur: Int
    /// Canal DDC propre à cet écran (externe uniquement). nil si aucun service n'a pu lui être associé.
    let cible: CibleDDC?

    /// Où en est la valeur affichée par un curseur DDC.
    enum EtatValeur {
        case lecture    // lecture en cours, 50 % provisoire
        case lue        // valeur réelle de l'écran
        case nonLue     // l'écran n'a pas répondu : 50 % par défaut
        case nonGeree   // l'écran a répondu qu'il ne gère pas ce réglage : curseur masqué
    }

    @Published var luminosite = 50.0
    @Published var volume = 50.0
    @Published var etatLuminosite = EtatValeur.lecture
    @Published var etatVolume = EtatValeur.lecture
    @Published var erreurEnvoi = false
    /// Aucune réponse DDC/CI ni pour la luminosité ni pour le volume : l'écran n'écoute pas le DDC
    /// (non géré, ou désactivé dans son menu). Les curseurs DDC sont alors masqués.
    @Published var ddcMuet = false
    /// Luminosité logicielle (atténuation de l'image) pour les écrans externes sans DDC, en %.
    /// Mémorisée par modèle d'écran et réappliquée au lancement.
    @Published var luminositeLogicielle = 100.0
    @Published var erreurAttenuation = false
    /// Identifie le modèle d'écran (fabricant, modèle, n° de série) pour mémoriser ses réglages.
    private var cleEcran: String {
        "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }
    private var cleAttenuation: String { "attenuation-\(cleEcran)" }
    private var cleSansDDC: String { "sansDDC-\(cleEcran)" }
    private var cleResolution: String { "resolution-\(cleEcran)" }
    private var cleFavoris: String { "favoris-\(cleEcran)" }

    /// Résolutions favorites (3 au plus), affichées en boutons sous le curseur.
    @Published private(set) var favoris: [Resolution] = []
    static let maxFavoris = 3

    /// Résolutions au format de la dalle (pour le curseur) et dans les autres formats (menu).
    let resolutions: [Resolution]
    let autresResolutions: [Resolution]
    /// Position du curseur de résolution (indice dans `resolutions`).
    @Published var indiceResolution = 0.0
    @Published var resolutionActuelle: Resolution?
    @Published var erreurResolution = false
    /// Curseurs déjà bougés : une lecture qui arrive après ne doit pas écraser le choix de l'utilisateur.
    private var touches: Set<CommandeDDC> = []

    init(ecran: NSScreen, id: CGDirectDisplayID, cible: CibleDDC?) {
        self.id = id
        nom = ecran.localizedName
        estIntegre = CGDisplayIsBuiltin(id) != 0
        estPrincipal = CGDisplayIsMain(id) != 0
        largeur = Int(ecran.frame.width)
        hauteur = Int(ecran.frame.height)
        self.cible = cible
        (resolutions, autresResolutions) = Resolutions.lister(id)
        placerCurseurResolution()
        chargerFavoris()
        // Écran déjà connu sans DDC : on affiche tout de suite le curseur logiciel (la lecture DDC reste refaite).
        ddcMuet = !estIntegre && UserDefaults.standard.bool(forKey: cleSansDDC)
        if !estIntegre, let memorisee = UserDefaults.standard.object(forKey: cleAttenuation) as? Double {
            luminositeLogicielle = memorisee
            reappliquerAttenuation()
        }
    }

    /// Applique la luminosité logicielle du curseur et la mémorise.
    func appliquerAttenuation() {
        erreurAttenuation = !Attenuation.appliquer(id, pourcentage: Int(luminositeLogicielle.rounded()))
        UserDefaults.standard.set(luminositeLogicielle.rounded(), forKey: cleAttenuation)
    }

    /// Après une veille ou un changement de configuration, macOS peut avoir remis l'image d'origine.
    func reappliquerAttenuation() {
        guard !estIntegre, luminositeLogicielle < 100 else { return }
        erreurAttenuation = !Attenuation.appliquer(id, pourcentage: Int(luminositeLogicielle.rounded()))
    }

    /// Met le curseur sur la résolution actuelle (ou la plus proche en largeur si elle est d'un autre format).
    private func placerCurseurResolution() {
        let actuelle = Resolutions.actuelle(id)
        resolutionActuelle = actuelle
        guard let actuelle, !resolutions.isEmpty else { return }
        let indice = resolutions.firstIndex { $0.id == actuelle.id }
            ?? resolutions.indices.min { abs(resolutions[$0].largeur - actuelle.largeur)
                < abs(resolutions[$1].largeur - actuelle.largeur) } ?? 0
        indiceResolution = Double(indice)
    }

    /// Résolution désignée par le curseur.
    var resolutionDuCurseur: Resolution? {
        let indice = Int(indiceResolution.rounded())
        return resolutions.indices.contains(indice) ? resolutions[indice] : nil
    }

    var toutesResolutions: [Resolution] { resolutions + autresResolutions }

    func appliquerResolution(_ resolution: Resolution?) {
        guard let resolution else { return }
        // Choix explicite dans PerfectDisplay : c'est la résolution à remettre au prochain branchement.
        UserDefaults.standard.set(resolution.id, forKey: cleResolution)
        guard resolution.id != resolutionActuelle?.id else { return }
        let reussi = Resolutions.appliquer(resolution, a: id)
        erreurResolution = !reussi
        // En cas de réussite, macOS envoie un changement de configuration et la liste est reconstruite.
        if !reussi { placerCurseurResolution() }
    }

    /// Résolution à remettre au branchement : la dernière choisie si elle fait partie des favoris
    /// (ou s'il n'y a pas de favori), sinon le premier favori.
    private var idAremettre: String? {
        let preferee = UserDefaults.standard.string(forKey: cleResolution)
        let ids = UserDefaults.standard.stringArray(forKey: cleFavoris) ?? []
        if let preferee, ids.isEmpty || ids.contains(preferee) { return preferee }
        return ids.first
    }

    /// Retrouve une résolution par son identifiant. Une résolution non HiDPI introuvable peut être
    /// remplacée par la même taille en HiDPI ; l'inverse non (l'image deviendrait floue).
    private func resolution(pour identifiant: String) -> Resolution? {
        if let exacte = toutesResolutions.first(where: { $0.id == identifiant }) { return exacte }
        guard !identifiant.hasSuffix("-hidpi") else { return nil }
        return toutesResolutions.first { $0.hiDPI && "\($0.largeur)x\($0.hauteur)" == identifiant }
    }

    /// Écran externe qui vient d'être branché (ou app qui démarre) : macOS revient souvent à sa
    /// résolution par défaut ; on remet celle que tu as choisie. Renvoie true si un changement a été demandé.
    @discardableResult
    func remettreResolutionPreferee() -> Bool {
        guard !estIntegre,
              let identifiant = idAremettre,
              let resolution = resolution(pour: identifiant),
              resolution.id != Resolutions.actuelle(id)?.id else { return false }
        erreurResolution = !Resolutions.appliquer(resolution, a: id)
        return true
    }

    var actuelleEstFavorite: Bool { favoris.contains { $0.id == resolutionActuelle?.id } }
    var favorisPleins: Bool { favoris.count >= Self.maxFavoris }

    /// Ajoute la résolution actuelle aux favoris, ou l'en retire.
    func basculerFavori() {
        guard let actuelle = resolutionActuelle else { return }
        var ids = UserDefaults.standard.stringArray(forKey: cleFavoris) ?? []
        if let position = ids.firstIndex(of: actuelle.id) {
            ids.remove(at: position)
        } else if ids.count < Self.maxFavoris {
            ids.append(actuelle.id)
            // Une résolution mise en favori devient celle à remettre au prochain branchement.
            UserDefaults.standard.set(actuelle.id, forKey: cleResolution)
        }
        UserDefaults.standard.set(ids, forKey: cleFavoris)
        chargerFavoris()
    }

    private func chargerFavoris() {
        let ids = UserDefaults.standard.stringArray(forKey: cleFavoris) ?? []
        favoris = toutesResolutions
            .filter { ids.contains($0.id) }
            .sorted { ($0.largeur, $0.hauteur) < ($1.largeur, $1.hauteur) }
    }

    // MARK: Résolutions HiDPI supplémentaires (fichier de surcharge système)

    @Published var messageHiDPI: String?
    /// Proposé seulement si une sauvegarde existe et diffère du fichier actuel.
    var restaurationHiDPIUtile: Bool { !estIntegre && ResolutionsHiDPI.restaurationUtile(id) }

    func installerHiDPI() {
        afficher(ResolutionsHiDPI.installer(id, nom: nom))
    }

    func restaurerHiDPI() {
        afficher(ResolutionsHiDPI.restaurer(id, nom: nom))
    }

    private func afficher(_ resultat: ResolutionsHiDPI.Resultat) {
        switch resultat {
        case .installe:
            let nombre = ResolutionsHiDPI.taillesApparentes(id).count
            messageHiDPI = "\(nombre) résolutions HiDPI installées. Débranche puis rebranche l'écran pour les voir."
        case .restaure:
            messageHiDPI = "Résolutions précédentes restaurées. Débranche puis rebranche l'écran pour les retrouver."
        case .annule:
            messageHiDPI = nil
        case .echec(let raison):
            messageHiDPI = "Échec : \(raison)"
        }
    }

    var type: String { estIntegre ? "Écran intégré" : "Écran externe" }

    /// Envoie la valeur courante d'un curseur à l'écran, sans bloquer l'interface.
    func envoyer(_ commande: CommandeDDC) {
        let valeur = Int((commande == .luminosite ? luminosite : volume).rounded())
        if estIntegre {
            // DisplayServices répond tout de suite : pas besoin de passer par la file DDC.
            guard commande == .luminosite else { return }
            erreurEnvoi = !LuminositeInterne.ecrire(id, pourcentage: valeur)
            return
        }
        guard let cible else { return }
        touches.insert(commande)
        fileDDC.async {
            let reussi = cible.ecrire(commande, pourcentage: valeur)
            DispatchQueue.main.async { self.erreurEnvoi = !reussi }
        }
    }

    /// Lit la luminosité (et le volume pour un externe) actuels de l'écran pour initialiser les curseurs.
    func lireValeurs() {
        if estIntegre {
            // Relue à chaque ouverture du menu : les touches du clavier la changent souvent.
            if let pourcentage = LuminositeInterne.lire(id) {
                luminosite = Double(pourcentage)
                etatLuminosite = .lue
            } else {
                etatLuminosite = .nonLue
            }
            return
        }
        guard let cible else { return }
        fileDDC.async {
            let luminosite = cible.lire(.luminosite)
            let volume = cible.lire(.volume)
            DispatchQueue.main.async {
                self.appliquer(luminosite, .luminosite)
                self.appliquer(volume, .volume)
                self.ddcMuet = self.etatLuminosite == .nonLue && self.etatVolume == .nonLue
                UserDefaults.standard.set(self.ddcMuet, forKey: self.cleSansDDC)
            }
        }
    }

    private func appliquer(_ lecture: CibleDDC.Lecture, _ commande: CommandeDDC) {
        let etat: EtatValeur
        switch lecture {
        case .valeur(let pourcentage):
            etat = .lue
            if !touches.contains(commande) {
                if commande == .luminosite { luminosite = Double(pourcentage) } else { volume = Double(pourcentage) }
            }
        case .nonGere:
            etat = .nonGeree
        case .echec:
            etat = .nonLue
        }
        if commande == .luminosite { etatLuminosite = etat } else { etatVolume = etat }
    }
}

/// Liste des écrans connectés, recalculée à la demande et à chaque changement de configuration.
@MainActor
final class ListeEcrans: ObservableObject {
    @Published private(set) var ecrans: [ModeleEcran] = []
    /// Recopie de l'écran principal : proposée dès que plusieurs écrans sont branchés.
    @Published private(set) var recopiePossible = false
    @Published private(set) var recopieActive = false
    @Published private(set) var erreurRecopie = false
    private var observateurs: [NSObjectProtocol] = []
    /// Écrans présents à la dernière actualisation (vide au lancement : tous sont « nouveaux »).
    private var idsConnus: Set<CGDirectDisplayID> = []

    init() {
        actualiser()
        observateurs.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.actualiser() }
        })
        // Au réveil, macOS remet parfois l'image d'origine : on réapplique l'atténuation un peu après.
        let espaceDeTravail = NSWorkspace.shared.notificationCenter
        for nom in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observateurs.append(espaceDeTravail.addObserver(forName: nom, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    self?.ecrans.forEach { $0.reappliquerAttenuation() }
                }
            })
        }
    }

    func reglerRecopie(_ activer: Bool) {
        erreurRecopie = !Recopie.regler(activer)
        actualiserRecopie()
    }

    private func actualiserRecopie() {
        recopiePossible = Recopie.ecransBranches().count > 1
        recopieActive = Recopie.estActive
    }

    func actualiser() {
        actualiserRecopie()
        let cle = NSDeviceDescriptionKey("NSScreenNumber")
        let presents: [(NSScreen, CGDirectDisplayID)] = NSScreen.screens.compactMap { ecran in
            guard let id = ecran.deviceDescription[cle] as? CGDirectDisplayID else { return nil }
            return (ecran, id)
        }
        // Le parcours de l'IORegistry prend quelques dizaines de ms : hors du fil principal.
        let ids = presents.map(\.1)
        Task {
            let cibles = await withCheckedContinuation { suite in
                fileDDC.async { suite.resume(returning: associerCiblesDDC(ids)) }
            }
            ecrans = presents
                .map { ModeleEcran(ecran: $0.0, id: $0.1, cible: cibles[$0.1]) }
                .sorted { $0.estIntegre && !$1.estIntegre }
            ecrans.forEach { $0.lireValeurs() }
            let nouveaux = ecrans.filter { !idsConnus.contains($0.id) }.map(\.id)
            idsConnus = Set(ids)
            remettreResolutions(nouveaux)
        }
    }

    /// Juste après un branchement, macOS n'a pas toujours fini de préparer l'écran : on remet la
    /// résolution tout de suite, puis on revérifie 2 s et 5 s plus tard.
    private func remettreResolutions(_ nouveaux: [CGDirectDisplayID]) {
        guard !nouveaux.isEmpty else { return }
        ecrans.filter { nouveaux.contains($0.id) }.forEach { $0.remettreResolutionPreferee() }
        Task {
            for delai: UInt64 in [2, 3] {
                try? await Task.sleep(nanoseconds: delai * 1_000_000_000)
                ecrans.filter { nouveaux.contains($0.id) }.forEach { $0.remettreResolutionPreferee() }
            }
        }
    }

    /// À l'ouverture du menu : remet à jour la luminosité de l'écran intégré (lecture instantanée).
    func relireEcranIntegre() {
        ecrans.filter(\.estIntegre).forEach { $0.lireValeurs() }
    }
}
