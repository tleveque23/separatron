import SwiftUI

/// Help > Separatron Help (⌘?): every feature, in the app's language, and
/// Help > Keyboard Shortcuts (⌘/): every menu's shortcuts in a table.
/// The Rust app has the same help (`crates/separatron-app/help/`).
struct HelpView: View {
    var body: some View {
        TextPage(blocks: HelpText.blocks())
            .frame(minWidth: 560, idealWidth: 720, minHeight: 480, idealHeight: 760)
            .noInitialFocus()
    }
}

/// Help > What's New in Separatron: what the version brings, in the app's language. Opens by itself at
/// the first launch of a newer version (`WhatsNewRules`), and with ⌥⇧⌘N. The Rust app has the same
/// (`crates/separatron-app/whats_new/`); its text follows `docs/release-notes/`.
struct WhatsNewView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            TextPage(blocks: HelpText.parse(HelpText.isFrench ? WhatsNewText.fr : WhatsNewText.en))
            Divider()
            HStack {
                Spacer()
                Button("Continue") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(Space.lg)
        }
        .frame(minWidth: 480, idealWidth: 560, minHeight: 400, idealHeight: 560)
        .noInitialFocus()
    }
}

/// What's New, in English and in French, like the help: `# ` the title, `## ` a section, `- ` an item.
enum WhatsNewText {
    static let en = #"""
# What’s New in Separatron \#(AppModel.installedVersion)

## Tempo

- After each separation, Separatron finds the beats of the song and shows its **tempo in BPM** in the player bar.
- Click it to set another tempo: type it, a BPM up or down, halve or double it, or click **Tap** on the beats. **Use** goes back to the tempo found. **Song > Find Tempo Again** (⌥⌘B) finds it in songs separated before.

## Loop a part

- Drag on the time ruler over the tracks to choose a part: it starts and ends on the beats (hold ⌥ to leave them).
- Grab it on the ruler to move it, drag its edges to resize it. **Loop** (⌘L) plays it over and over with no gap; turning **Loop** off removes it.
- **I** and **O** set its start and end at the playhead.

## Metronome

- A **Metronome** track under the others (⌘B) clicks on the beats, with its volume and its sound: click, wood block, or beep. The first beat of each bar is higher.
- With the tempo found, it follows the band; with a tempo you set, it keeps that tempo. It stays in time at any speed.

## Better

- The playhead is one line from the time ruler down to the last track.
"""#

    static let fr = #"""
# Nouveautés de Separatron \#(AppModel.installedVersion)

## Tempo

- Après chaque séparation, Separatron trouve les temps du morceau et affiche son **tempo en BPM** dans la barre du lecteur.
- Cliquez dessus pour choisir un autre tempo : tapez-le, un BPM de plus ou de moins, divisez-le ou doublez-le, ou cliquez sur **Taper** au rythme des temps. **Utiliser** revient au tempo trouvé. **Morceau > Trouver le tempo de nouveau** (⌥⌘B) le trouve dans les morceaux séparés avant.

## Boucler une partie

- Glissez sur la règle du temps au-dessus des pistes pour choisir une partie : elle commence et finit sur les temps (maintenez ⌥ pour s’en détacher).
- Saisissez-la sur la règle pour la déplacer, glissez ses bords pour la redimensionner. **Boucle** (⌘L) la fait jouer encore et encore, sans coupure ; couper **Boucle** l’efface.
- **I** et **O** placent son début et sa fin à la tête de lecture.

## Métronome

- Une piste **Métronome** sous les autres (⌘B) bat les temps, avec son volume et son son : clic, bloc de bois ou bip. Le premier temps de chaque mesure est plus aigu.
- Avec le tempo trouvé, il suit les musiciens ; avec un tempo choisi, il garde ce tempo. Il reste en mesure à toutes les vitesses.

## Amélioré

- La tête de lecture est une seule ligne, de la règle du temps jusqu’à la dernière piste.
"""#
}

/// Text in blocks, as the help and What's New show it.
struct TextPage: View {
    let blocks: [HelpText.Block]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.sm) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .title(let text):
                        Text(text)
                            .font(.largeTitle.bold())
                    case .heading(let text):
                        Text(text)
                            .font(.title2.bold())
                            .padding(.top, Space.lg)
                    case .bullet(let text):
                        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                            Text(verbatim: "•")
                                .accessibilityHidden(true)
                            Text(HelpText.styled(text))
                        }
                    case .paragraph(let text):
                        Text(HelpText.styled(text))
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: 640, alignment: .leading)
            .padding(Space.section)
            .frame(maxWidth: .infinity)
        }
    }
}

/// The help's text: `# ` the title, `## ` a section, `- ` an item, `**bold**` and `[links](…)`.
enum HelpText {
    enum Block: Equatable {
        case title(String), heading(String), bullet(String), paragraph(String)
    }

    static var isFrench: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("fr") == true
    }

    static func blocks(french: Bool = isFrench) -> [Block] {
        parse(french ? fr : en)
    }

    static func parse(_ text: String) -> [Block] {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { line in
            if line.hasPrefix("## ") { return .heading(String(line.dropFirst(3))) }
            if line.hasPrefix("# ") { return .title(String(line.dropFirst(2))) }
            if line.hasPrefix("- ") { return .bullet(String(line.dropFirst(2))) }
            return .paragraph(line)
        }
    }

    static func styled(_ line: String) -> AttributedString {
        (try? AttributedString(markdown: line)) ?? AttributedString(line)
    }

    static let en = #"""
# Separatron Help

Separatron splits a song into its instruments, finds its chords and its lyrics, and plays them back together so you can practice, learn, or sing along. Everything runs on this computer.

## Add songs

- **File > Import…** adds audio files (MP3, WAV, AIFF, M4A, FLAC, CAF). You can also drag files onto the window. The import sheet fills in the title and the artist from the file; change them if needed and choose a preset.
- **File > Import from YouTube…** downloads one song from a YouTube or YouTube Music link, then separates it. In Settings > Engine, you can choose the browser whose YouTube session is used, for songs that need an account.
- The search field over the list finds songs by title or artist. **Edit Song…** changes a song's title and artist; **Delete Song…** removes it, with Undo.

## Separate a song

- The first separation installs the engine (Python and the models). It takes a few minutes, once.
- Three presets: **Fast** (6 tracks, under a minute), **Standard** (6 tracks with better vocals) and **Maximum** (12 tracks: lead and backing vocals, drums in detail).
- **Song > Separate** uses the song's preset; **Separate With** picks another one. One song is separated at a time; the others wait in line. **Cancel Separation** stops it.

## Play and mix the tracks

- The bar at the top plays the song: back to start, play or pause, loop, the playhead, the volume, and the speed (slower or faster without changing the pitch). It stays at the top over the tracks and over the lyrics.
- Each track has its switch (on or off), **S** (solo: only this track), its volume and its pan. The drum parts are grouped under Drums, and can be shown one by one.
- Click or drag on a waveform to move the playhead. Zoom in and out to see a part of the song closely.
- The **Playback** and **Track** menus do all of this from the keyboard.

## Tempo, loop, and metronome

- After a separation, Separatron finds the beats of the song and its tempo, shown in BPM in the bar at the top. Click it to set another tempo: type it, halve or double it, or click **Tap** on the beats. **Use** goes back to the tempo found. **Song > Find Tempo Again** finds it again.
- Drag on the time ruler over the tracks to choose a part to loop: it starts and ends on the beats (hold ⌥ to leave them). Drag its edges to resize it, or grab it on the ruler to move it; **Loop** plays it over and over, and turning **Loop** off removes it. **I** and **O** set its start and end at the playhead; **Playback > Clear Loop** loops the whole song again.
- The **Metronome** track under the others clicks on the beats: its switch, its volume, and its sound (click, wood block, or beep), the first beat of each bar higher. With the tempo found, it follows the band; with a tempo set, it keeps that tempo from the first beat. It keeps time at any speed.

## Chords

- After a separation, Separatron finds the chords in the tracks without vocals and drums. **Chords** in the toolbar shows them under the tracks; click a chord to go there.
- **Capo** puts a capo on the song: the chords are shown as the shapes you play with the capo on that fret, while the song keeps its pitch.
- **Song > Find Chords Again** finds them again.

## Lyrics

- **Lyrics** in the toolbar shows the lyrics with the chords over the words. The line being sung is lit and the view follows the song; click a line to play from there.
- The lyrics come from LRCLIB when the song is known there (Settings > General), otherwise they are heard in the vocals. **Song > Find Lyrics Again** finds them again.
- The button under the lyrics opens the track controls: turn tracks on or off and set their volume without leaving the lyrics.

## Edit the lyrics and chords

- **Edit** (on the Lyrics page) opens the editor. Click a line to type in it; Return cuts a line, Backspace at its start joins it to the one before.
- Click a chord to rename it, move it, or delete it; drag a chord onto any letter. Save keeps the changes.
- **Revert to Original Lyrics and Chords…** brings back the lyrics or the chords as they were found.

## Export

- **Export…** saves the tracks one by one or the mix of the tracks that are on, in WAV, FLAC, or AAC.
- **Export Lyrics as PDF or Word…** saves the lyrics with their chords, in one or two columns, with the font size and margins you choose. The PDF is ready to print. The Word document (.docx) opens in Word, Pages, LibreOffice, or Google Docs, ready to edit: every letter has the same width, so the chords stay over their letters.
- This export can then be imported into an app like [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428?l=fr-CA), a digital binder for your scores, tabs, and chord charts.

## Playlists

- **File > New Playlist** makes a playlist. Add songs with **Add Songs to Playlist…**, from the Edit menu, or by dragging songs onto the playlist in the sidebar.

## Settings

- **General**: the language, the confirmation before deleting, the preset used by default, and the lyrics search online.
- **Engine**: where the engine is installed, its state, and Reinstall; the browser used for YouTube.
- **Appearance**: light, dark or as the system, and the accent color.

## Keyboard shortcuts

Every action has a menu item and a keyboard shortcut. **Help > Keyboard Shortcuts** lists them all.
"""#

    static let fr = #"""
# Aide de Separatron

Separatron sépare un morceau en ses instruments, trouve ses accords et ses paroles, et les fait jouer ensemble pour pratiquer, apprendre ou chanter. Tout se passe sur cet ordinateur.

## Ajouter des morceaux

- **Fichier > Importer…** ajoute des fichiers audio (MP3, WAV, AIFF, M4A, FLAC, CAF). Vous pouvez aussi glisser des fichiers sur la fenêtre. La fenêtre d’importation remplit le titre et l’artiste à partir du fichier ; modifiez-les au besoin et choisissez un préréglage.
- **Fichier > Importer depuis YouTube…** télécharge un morceau à partir d’un lien YouTube ou YouTube Music, puis le sépare. Dans Réglages > Moteur, vous pouvez choisir le navigateur dont la session YouTube est utilisée, pour les morceaux qui demandent un compte.
- Le champ de recherche au-dessus de la liste trouve les morceaux par titre ou par artiste. **Modifier le morceau…** change son titre et son artiste ; **Supprimer le morceau…** le retire, avec Annuler.

## Séparer un morceau

- La première séparation installe le moteur (Python et les modèles). Cela prend quelques minutes, une seule fois.
- Trois préréglages : **Rapide** (6 pistes, moins d’une minute), **Standard** (6 pistes avec de meilleures voix) et **Maximum** (12 pistes : voix principale et chœurs, batterie en détail).
- **Morceau > Séparer** utilise le préréglage du morceau ; **Séparer avec** en choisit un autre. Un seul morceau est séparé à la fois ; les autres attendent leur tour. **Annuler la séparation** l’arrête.

## Écouter et mixer les pistes

- La barre du haut fait jouer le morceau : retour au début, lecture ou pause, boucle, la tête de lecture, le volume et la vitesse (plus lent ou plus rapide sans changer la hauteur). Elle reste en haut, au-dessus des pistes comme des paroles.
- Chaque piste a son interrupteur (active ou non), **S** (solo : seulement cette piste), son volume et son panoramique. Les parties de la batterie sont regroupées sous Batterie et peuvent être affichées une à une.
- Cliquez ou glissez sur une forme d’onde pour déplacer la tête de lecture. Zoomez pour voir une partie du morceau de près.
- Les menus **Lecture** et **Piste** font tout cela au clavier.

## Tempo, boucle et métronome

- Après une séparation, Separatron trouve les temps du morceau et son tempo, affiché en BPM dans la barre du haut. Cliquez dessus pour choisir un autre tempo : tapez-le, divisez-le ou doublez-le, ou cliquez sur **Taper** au rythme des temps. **Utiliser** revient au tempo trouvé. **Morceau > Trouver le tempo de nouveau** relance la recherche.
- Glissez sur la règle du temps au-dessus des pistes pour choisir une partie à faire jouer en boucle : elle commence et finit sur les temps (maintenez ⌥ pour s’en détacher). Glissez ses bords pour la redimensionner, ou saisissez-la sur la règle pour la déplacer ; **Boucle** la fait jouer encore et encore, et couper **Boucle** l’efface. **I** et **O** placent son début et sa fin à la tête de lecture ; **Lecture > Effacer la boucle** fait de nouveau boucler tout le morceau.
- La piste **Métronome**, sous les autres, bat les temps : son interrupteur, son volume et son son (clic, bloc de bois ou bip), le premier temps de chaque mesure plus aigu. Avec le tempo trouvé, il suit les musiciens ; avec un tempo choisi, il garde ce tempo à partir du premier temps. Il reste en mesure à toutes les vitesses.

## Accords

- Après une séparation, Separatron trouve les accords dans les pistes sans voix ni batterie. **Accords** dans la barre d’outils les affiche sous les pistes ; cliquez sur un accord pour y aller.
- **Capo** met un capodastre sur le morceau : les accords sont affichés comme les formes à jouer avec le capo sur cette case, et le morceau garde sa hauteur.
- **Morceau > Trouver les accords de nouveau** relance la recherche.

## Paroles

- **Paroles** dans la barre d’outils affiche les paroles avec les accords au-dessus des mots. La ligne chantée est éclairée et la vue suit le morceau ; cliquez sur une ligne pour jouer à partir de là.
- Les paroles viennent de LRCLIB quand le morceau y est connu (Réglages > Général), sinon elles sont entendues dans les voix. **Morceau > Trouver les paroles de nouveau** relance la recherche.
- Le bouton sous les paroles ouvre les contrôles des pistes : activez ou coupez des pistes et réglez leur volume sans quitter les paroles.

## Modifier les paroles et les accords

- **Modifier** (sur la page des paroles) ouvre l’éditeur. Cliquez sur une ligne pour y écrire ; Retour coupe une ligne, Effacer à son début la joint à la précédente.
- Cliquez sur un accord pour le renommer, le déplacer ou le supprimer ; glissez un accord sur n’importe quelle lettre. Enregistrer garde les changements.
- **Revenir aux paroles et accords d’origine…** remet les paroles ou les accords tels qu’ils ont été trouvés.

## Exporter

- **Exporter…** enregistre les pistes une à une ou le mixage des pistes actives, en WAV, FLAC ou AAC.
- **Exporter les paroles en PDF ou Word…** enregistre les paroles avec leurs accords, sur une ou deux colonnes, avec la taille de police et les marges choisies. Le PDF est prêt à imprimer. Le document Word (.docx) s’ouvre dans Word, Pages, LibreOffice ou Google Docs, prêt à modifier : toutes les lettres ont la même largeur, donc les accords restent au-dessus de leurs lettres.
- Cette exportation peut ensuite être importée dans une application comme [FretBinder](https://apps.apple.com/ca/app/fretbinder/id6800051428?l=fr-CA), un cartable numérique pour vos partitions, tablatures et grilles d’accords.

## Listes de lecture

- **Fichier > Nouvelle liste de lecture** crée une liste. Ajoutez-y des morceaux avec **Ajouter des morceaux à la liste…**, depuis le menu Édition, ou en glissant des morceaux sur la liste dans la barre latérale.

## Réglages

- **Général** : la langue, la confirmation avant de supprimer, le préréglage par défaut et la recherche des paroles en ligne.
- **Moteur** : où le moteur est installé, son état et Réinstaller ; le navigateur utilisé pour YouTube.
- **Apparence** : clair, sombre ou comme le système, et la couleur d’accentuation.

## Raccourcis clavier

Chaque action a un élément de menu et un raccourci clavier. **Aide > Raccourcis clavier** les présente tous.
"""#
}

/// Every menu's shortcuts, as the menus show them.
struct ShortcutsView: View {
    struct Shortcut: Identifiable {
        let id = UUID()
        let action: LocalizedStringKey
        let keys: String
    }

    struct Group: Identifiable {
        let id = UUID()
        let menu: String
        let items: [Shortcut]
    }

    static let groups: [Group] = [
        Group(menu: String(localized: "menu.file", defaultValue: "File"), items: [
            .init(action: "Import…", keys: "⌘O"),
            .init(action: "Import from YouTube…", keys: "⇧⌘O"),
            .init(action: "New Playlist", keys: "⌘N"),
            .init(action: "Add Songs to Playlist…", keys: "⇧⌘A"),
            .init(action: "Export…", keys: "⌘E"),
            .init(action: "Export Lyrics as PDF or Word…", keys: "⇧⌘E"),
            .init(action: "Settings…", keys: "⌘,"),
        ]),
        Group(menu: String(localized: "menu.edit", defaultValue: "Edit"), items: [
            .init(action: "Undo", keys: "⌘Z"),
            .init(action: "Find Songs", keys: "⌘F"),
            .init(action: "Edit Song…", keys: "⌘I"),
            .init(action: "Delete Song…", keys: "⌘⌫"),
            .init(action: "Show in Finder", keys: "⇧⌘R"),
            .init(action: "Remove from Playlist", keys: "⌥⌘⌫"),
        ]),
        Group(menu: String(localized: "Song"), items: [
            .init(action: "Separate", keys: "⌘↩"),
            .init(action: "Cancel Separation", keys: "⌘."),
            .init(action: "Find Chords Again", keys: "⌥⌘K"),
            .init(action: "Find Lyrics Again", keys: "⌥⌘L"),
            .init(action: "Find Tempo Again", keys: "⌥⌘B"),
            .init(action: "Set Tempo…", keys: "⇧⌘B"),
            .init(action: "Raise Capo", keys: "⌥⌘↑"),
            .init(action: "Lower Capo", keys: "⌥⌘↓"),
            .init(action: "Edit Lyrics and Chords", keys: "⌥⌘E"),
            .init(action: "Save Lyrics and Chords", keys: "⌘S"),
            .init(action: "Cancel Editing", keys: "⌥⌘."),
            .init(action: "Move Chord Left", keys: "⌥⌘←"),
            .init(action: "Move Chord Right", keys: "⌥⌘→"),
            .init(action: "Revert to Original Lyrics and Chords…", keys: "⌥⇧⌘E"),
        ]),
        Group(menu: String(localized: "Playback"), items: [
            .init(action: "Play or Pause", keys: String(localized: "Space")),
            .init(action: "Go to Start", keys: "⌘←"),
            .init(action: "Back 5 Seconds", keys: "⌥⌘←"),
            .init(action: "Forward 5 Seconds", keys: "⌥⌘→"),
            .init(action: "Louder", keys: "⌘↑"),
            .init(action: "Softer", keys: "⌘↓"),
            .init(action: "Slower", keys: "⌘["),
            .init(action: "Faster", keys: "⌘]"),
            .init(action: "Normal Speed", keys: "⌥⌘0"),
            .init(action: "Loop", keys: "⌘L"),
            .init(action: "Set Loop Start", keys: "I"),
            .init(action: "Set Loop End", keys: "O"),
            .init(action: "Clear Loop", keys: "⇧⌘L"),
            .init(action: "Metronome", keys: "⌘B"),
        ]),
        Group(menu: String(localized: "Track"), items: [
            .init(action: "Previous Track", keys: "⌥↑"),
            .init(action: "Next Track", keys: "⌥↓"),
            .init(action: "Track On", keys: "M"),
            .init(action: "Solo Track", keys: "S"),
            .init(action: "Show Drum Tracks", keys: "⇧⌘D"),
            .init(action: "Drum Tracks On", keys: "⌥⇧⌘D"),
            .init(action: "Turn All Tracks Off", keys: "⌥⇧⌘M"),
            .init(action: "Turn All Tracks On", keys: "⇧⌘M"),
        ]),
        Group(menu: String(localized: "menu.view", defaultValue: "View"), items: [
            .init(action: "Tracks", keys: "⌘1"),
            .init(action: "Lyrics", keys: "⌘2"),
            .init(action: "Track Controls", keys: "⌘T"),
            .init(action: "Show Chords", keys: "⇧⌘K"),
            .init(action: "Zoom In", keys: "⌘+"),
            .init(action: "Zoom Out", keys: "⌘-"),
            .init(action: "Show Whole Song", keys: "⌘0"),
            .init(action: "Show Inspector", keys: "⌥⌘I"),
        ]),
        Group(menu: String(localized: "menu.help", defaultValue: "Help"), items: [
            .init(action: "Separatron Help", keys: "⌘?"),
            .init(action: "Keyboard Shortcuts", keys: "⌘/"),
        ]),
    ]

    var body: some View {
        Form {
            ForEach(Self.groups) { group in
                Section(group.menu) {
                    ForEach(group.items) { item in
                        LabeledContent(item.action) {
                            Text(verbatim: item.keys)
                                .font(.body.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, idealWidth: 480, minHeight: 480, idealHeight: 720)
        .noInitialFocus()
    }
}

/// Help > Separatron Help and Keyboard Shortcuts, in place of the system's search.
struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Separatron Help") { openWindow(id: "help") }
                .keyboardShortcut("?", modifiers: .command)
            Button("Keyboard Shortcuts") { openWindow(id: "shortcuts") }
                .keyboardShortcut("/", modifiers: .command)
            Divider()
            Button("What’s New in Separatron") { openWindow(id: "whatsnew") }
        }
    }
}
