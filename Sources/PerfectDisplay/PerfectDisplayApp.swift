import AppKit
import SwiftUI

/// Curseur 0–100 % avec icône, libellé et valeur.
/// `envoi` est appelé quand on relâche, ou en continu pendant le glissement si `continu` est vrai.
struct Curseur: View {
    let titre: String
    let icone: String
    @Binding var valeur: Double
    var note: String?
    var aide: String?
    var continu = false
    let envoi: () -> Void
    @State private var enGlissement = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(titre)
                if let note {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .help(aide ?? "")
                }
                Spacer()
                Text(verbatim: "\(Int(valeur.rounded())) %").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            HStack {
                Image(systemName: icone).frame(width: 16).foregroundStyle(.secondary)
                Slider(value: $valeur, in: 0...100) { enCours in
                    enGlissement = enCours
                    if !enCours { envoi() }
                }
                .controlSize(.small)
                .onChange(of: valeur) { _ in
                    if continu && enGlissement { envoi() }
                }
            }
        }
    }
}

/// Luminosité logicielle d'un écran sans DDC : le Mac assombrit l'image, pas le rétroéclairage.
struct CurseurLogiciel: View {
    @ObservedObject var ecran: ModeleEcran

    var body: some View {
        Curseur(titre: "Luminosité", icone: "sun.min", valeur: $ecran.luminositeLogicielle,
                note: "logicielle",
                aide: "L'image est assombrie par le Mac ; le rétroéclairage de l'écran ne change pas. Active seulement tant que PerfectDisplay est ouvert.",
                continu: true) {
            ecran.appliquerAttenuation()
        }
        if ecran.erreurAttenuation {
            Text("Atténuation impossible").font(.caption).foregroundStyle(.red)
        }
    }
}

/// Curseur de résolution : glisser pour choisir, la résolution change au relâchement.
struct CurseurResolution: View {
    @ObservedObject var ecran: ModeleEcran
    @State private var enGlissement = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text("Résolution")
                Spacer()
                Text(libelle).monospacedDigit().foregroundStyle(.secondary)
                Button {
                    ecran.basculerFavori()
                } label: {
                    Image(systemName: ecran.actuelleEstFavorite ? "star.fill" : "star")
                        .foregroundStyle(ecran.actuelleEstFavorite ? Color.yellow : Color.secondary)
                }
                .buttonStyle(.borderless)
                .disabled(!ecran.actuelleEstFavorite && ecran.favorisPleins)
                .help(ecran.actuelleEstFavorite ? "Retirer des favoris"
                      : ecran.favorisPleins ? "3 favoris au maximum" : "Ajouter aux favoris")
            }
            .font(.caption)
            if !ecran.favoris.isEmpty {
                HStack(spacing: 6) {
                    ForEach(ecran.favoris) { favori in
                        let actif = favori.id == ecran.resolutionActuelle?.id
                        Button {
                            ecran.appliquerResolution(favori)
                        } label: {
                            Text(verbatim: "\(favori.largeur) x \(favori.hauteur)")
                                .font(.caption2)
                                .monospacedDigit()
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(actif ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.15)))
                        }
                        .buttonStyle(.plain)
                        .help(favori.libelle)
                    }
                }
                .padding(.leading, 24)
            }
            if ecran.resolutions.count > 1 {
                HStack {
                    Image(systemName: "aspectratio").frame(width: 16).foregroundStyle(.secondary)
                    Slider(value: $ecran.indiceResolution, in: 0...Double(ecran.resolutions.count - 1)) { enCours in
                        enGlissement = enCours
                        if !enCours {
                            ecran.indiceResolution = ecran.indiceResolution.rounded()
                            ecran.appliquerResolution(ecran.resolutionDuCurseur)
                        }
                    }
                    .controlSize(.small)
                }
            }
            if !ecran.autresResolutions.isEmpty || ecran.restaurationHiDPIUtile {
                Menu("Autres résolutions") {
                    ForEach(ecran.autresResolutions) { resolution in
                        Button(resolution.libelle) { ecran.appliquerResolution(resolution) }
                    }
                    if ecran.restaurationHiDPIUtile {
                        Divider()
                        Button("Restaurer les résolutions précédentes…") { ecran.restaurerHiDPI() }
                    }
                }
                .menuStyle(.borderlessButton)
                .controlSize(.small)
                .fixedSize()
            }
            if ecran.erreurResolution {
                Text("Changement de résolution impossible").font(.caption).foregroundStyle(.red)
            }
            if let message = ecran.messageHiDPI {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Pendant le glissement : la résolution visée. Sinon : celle affichée en ce moment.
    private var libelle: String {
        if enGlissement, let visee = ecran.resolutionDuCurseur { return visee.libelle }
        return ecran.resolutionActuelle?.libelle ?? "inconnue"
    }
}

/// Bloc d'un écran : en-tête (icône, nom, type) puis ses curseurs.
struct BlocEcran: View {
    @ObservedObject var ecran: ModeleEcran

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: ecran.estIntegre ? "laptopcomputer" : "display")
                    .font(.title3)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(ecran.nom).font(.headline).lineLimit(1)
                        if ecran.estPrincipal {
                            Text("Principal")
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(.quaternary))
                        }
                    }
                    Text(verbatim: "\(ecran.type), \(ecran.largeur) x \(ecran.hauteur)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if ecran.estIntegre {
                Curseur(titre: "Luminosité", icone: "sun.max", valeur: $ecran.luminosite,
                        note: note(ecran.etatLuminosite), aide: "Valeur réelle inconnue : le curseur part de 50 %", continu: true) {
                    ecran.envoyer(.luminosite)
                }
                if ecran.erreurEnvoi {
                    Text("Envoi impossible").font(.caption).foregroundStyle(.red)
                }
            } else if ecran.ddcMuet || ecran.cible == nil {
                // Pas de DDC : luminosité logicielle seulement.
                CurseurLogiciel(ecran: ecran)
            } else {
                if ecran.etatLuminosite != .nonGeree {
                    Curseur(titre: "Luminosité", icone: "sun.max", valeur: $ecran.luminosite,
                            note: note(ecran.etatLuminosite), aide: "Valeur réelle inconnue : le curseur part de 50 %") {
                        ecran.envoyer(.luminosite)
                    }
                }
                if ecran.etatVolume != .nonGeree {
                    Curseur(titre: "Volume", icone: "speaker.wave.2", valeur: $ecran.volume,
                            note: note(ecran.etatVolume), aide: "Valeur réelle inconnue : le curseur part de 50 %") {
                        ecran.envoyer(.volume)
                    }
                }
                if ecran.erreurEnvoi {
                    Text("Envoi impossible").font(.caption).foregroundStyle(.red)
                }
            }

            CurseurResolution(ecran: ecran)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5)))
    }

    /// Petite mention à côté du libellé quand la valeur affichée n'est pas celle de l'écran.
    private func note(_ etat: ModeleEcran.EtatValeur) -> String? {
        switch etat {
        case .lecture: return "lecture…"
        case .nonLue: return "valeur non lue"
        case .lue, .nonGeree: return nil
        }
    }
}

struct MenuEcrans: View {
    @ObservedObject var liste: ListeEcrans
    @ObservedObject var ouvertureSession: OuvertureSession

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if liste.ecrans.isEmpty {
                Text("Recherche des écrans…").foregroundStyle(.secondary)
            }
            ForEach(liste.ecrans) { ecran in
                BlocEcran(ecran: ecran)
            }
            Divider()
            if liste.recopiePossible {
                Toggle("Recopier l'écran principal sur les autres", isOn: Binding(
                    get: { liste.recopieActive },
                    set: { liste.reglerRecopie($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
                if liste.erreurRecopie {
                    Text("Recopie impossible").font(.caption2).foregroundStyle(.red)
                }
            }
            if ouvertureSession.disponible {
                Toggle("Ouvrir à l'ouverture de session", isOn: Binding(
                    get: { ouvertureSession.active },
                    set: { ouvertureSession.regler($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
                if let message = ouvertureSession.message {
                    Text(message).font(.caption2).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Actualiser") { liste.actualiser() }
                Spacer()
                Button("Quitter") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding()
        .frame(width: 300)
        .onAppear { liste.relireEcranIntegre() }
    }
}

@main
struct PerfectDisplayApp: App {
    // Créés dès le lancement (et non à la première ouverture du menu) : l'atténuation mémorisée
    // et l'ouverture de session doivent s'appliquer même si on ne clique jamais sur l'icône.
    @StateObject private var liste = ListeEcrans()
    @StateObject private var ouvertureSession = OuvertureSession()

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuEcrans(liste: liste, ouvertureSession: ouvertureSession)
        } label: {
            Image(nsImage: IconeBarreMenus.image)
        }
        .menuBarExtraStyle(.window)
    }
}
