import AppKit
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
            VStack(alignment: .leading, spacing: Space.md) {
                HStack(spacing: Space.md) {
                    Text("Enjoying Separatron? Buy the developer a coffee.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    CoffeeButton()
                }
                FretBinderLink()
            }
            .padding(.horizontal, Space.section)
            .padding(.vertical, Space.md)
            Divider()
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

/// Help > About Separatron (the app menu's About item): the icon, the version, and the Buy Me a Coffee
/// link, which What's New shows on top too. The Rust app has the same (`help.rs`).
struct AboutView: View {
    /// The app's license and what it includes from others.
    static let notices = URL(string: "https://github.com/tleveque23/separatron/blob/master/THIRD-PARTY-NOTICES.md")!

    var body: some View {
        VStack(spacing: Space.sm) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text(verbatim: "Separatron")
                .font(.title.bold())
            Text("Version \(AppModel.installedVersion)")
                .foregroundStyle(.secondary)
            Text("Separates a song into its tracks, and finds its chords, lyrics, and tempo, so you can play along.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Enjoying Separatron? Buy the developer a coffee.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.md)
            CoffeeButton()
            Divider()
                .padding(.vertical, Space.md)
            FretBinderLink()
            Link("MIT license and third-party notices", destination: Self.notices)
                .font(.callout)
                .padding(.top, Space.md)
        }
        .padding(Space.section)
        .frame(width: 400)
        .noInitialFocus()
        .fitsContent()
    }
}

/// Buy Me a Coffee: its cup and its name in its own yellow, opens the page in the browser.
struct CoffeeButton: View {
    static let page = URL(string: "https://buymeacoffee.com/tleveque23")!

    var body: some View {
        Link(destination: Self.page) {
            HStack(spacing: Space.sm) {
                Image(nsImage: CoffeeIcon.image)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 20)
                    .accessibilityHidden(true)
                Text("Buy Me a Coffee")
                    .fontWeight(.semibold)
            }
            .foregroundStyle(Palette.coffeeInk)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs + Space.xs / 2)
            .background(Palette.coffee, in: Capsule())
        }
        .buttonStyle(.plain)
        // Not a stop for Tab: the window's default button keeps its accent.
        .focusable(false)
        .help(Self.page.absoluteString)
        .pointerStyle(.link)
    }
}

/// FretBinder, the same developer's app for guitarists: its icon, one sentence, and its App Store page.
struct FretBinderLink: View {
    static let page = URL(string: "https://apps.apple.com/app/fretbinder/id6800051428")!

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            if let icon = Bundle.main.image(forResource: "FretBinder") {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Try **FretBinder**, another app by the same developer: the ideal companion for guitarists.")
                    .fixedSize(horizontal: false, vertical: true)
                Link("See FretBinder in the App Store", destination: Self.page)
                    .focusable(false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Buy Me a Coffee's cup (from GitHub's funding links), drawn from its SVG.
enum CoffeeIcon {
    static let image: NSImage = NSImage(data: Data(svg.utf8)) ?? NSImage()

    private static let svg = #"""
<svg width="27" height="39" viewBox="0 0 27 39" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M14.3206 17.9122C12.9282 18.5083 11.3481 19.1842 9.30013 19.1842C8.44341 19.1824 7.59085 19.0649 6.76562 18.8347L8.18203 33.3768C8.23216 33.9847 8.50906 34.5514 8.95772 34.9645C9.40638 35.3776 9.994 35.6069 10.6039 35.6068C10.6039 35.6068 12.6122 35.7111 13.2823 35.7111C14.0036 35.7111 16.1662 35.6068 16.1662 35.6068C16.776 35.6068 17.3635 35.3774 17.8121 34.9643C18.2606 34.5512 18.5374 33.9846 18.5876 33.3768L20.1046 17.3073C19.4267 17.0757 18.7425 16.9219 17.9712 16.9219C16.6372 16.9214 15.5623 17.3808 14.3206 17.9122Z" fill="#FFDD00"></path>
  <path d="M26.6584 10.3609L26.4451 9.28509C26.2537 8.31979 25.8193 7.40768 24.8285 7.05879C24.5109 6.94719 24.1505 6.89922 23.907 6.66819C23.6634 6.43716 23.5915 6.07837 23.5351 5.74565C23.4308 5.13497 23.3328 4.52377 23.2259 3.91413C23.1336 3.39002 23.0606 2.80125 22.8202 2.32042C22.5073 1.6748 21.858 1.29723 21.2124 1.04743C20.8815 0.923938 20.5439 0.819467 20.2012 0.734533C18.5882 0.308987 16.8922 0.152536 15.2328 0.0633591C13.241 -0.046547 11.244 -0.0134338 9.25692 0.162444C7.77794 0.296992 6.22021 0.459701 4.81476 0.971295C4.30108 1.15851 3.77175 1.38328 3.38115 1.78015C2.90189 2.26775 2.74544 3.02184 3.09537 3.62991C3.34412 4.06172 3.7655 4.3668 4.21242 4.56862C4.79457 4.82867 5.40253 5.02654 6.02621 5.15896C7.76282 5.54279 9.56148 5.6935 11.3356 5.75765C13.302 5.83701 15.2716 5.77269 17.2286 5.56521C17.7126 5.51202 18.1956 5.44822 18.6779 5.37382C19.2458 5.28673 19.6103 4.54411 19.4429 4.02678C19.2427 3.40828 18.7045 3.16839 18.0959 3.26173C18.0062 3.27581 17.917 3.28885 17.8273 3.30189L17.7626 3.31128C17.5565 3.33735 17.3503 3.36169 17.1441 3.38429C16.7182 3.43018 16.2913 3.46773 15.8633 3.49693C14.9048 3.56368 13.9437 3.59445 12.9831 3.59602C12.0391 3.59602 11.0947 3.56942 10.1529 3.50736C9.72314 3.4792 9.29447 3.44339 8.86684 3.39993C8.67232 3.37959 8.47832 3.35821 8.28432 3.33422L8.0997 3.31076L8.05955 3.30502L7.86816 3.27738C7.47703 3.21845 7.0859 3.15066 6.69895 3.06878C6.6599 3.06012 6.62498 3.03839 6.59994 3.0072C6.57491 2.976 6.56127 2.9372 6.56127 2.8972C6.56127 2.85721 6.57491 2.81841 6.59994 2.78721C6.62498 2.75602 6.6599 2.73429 6.69895 2.72563H6.70625C7.04158 2.65418 7.37951 2.59317 7.71849 2.53997C7.83148 2.52224 7.94482 2.50486 8.05851 2.48782H8.06164C8.27389 2.47374 8.48718 2.43567 8.69839 2.41064C10.536 2.2195 12.3845 2.15434 14.231 2.2156C15.1275 2.24168 16.0234 2.29435 16.9157 2.38509C17.1076 2.40491 17.2985 2.42577 17.4894 2.44923C17.5624 2.4581 17.6359 2.46853 17.7094 2.47739L17.8575 2.49878C18.2893 2.56309 18.7189 2.64115 19.1462 2.73293C19.7793 2.87061 20.5923 2.91546 20.8739 3.60906C20.9636 3.82913 21.0043 4.07371 21.0538 4.30474L21.1169 4.59939C21.1186 4.60467 21.1198 4.61008 21.1206 4.61555C21.2697 5.31089 21.4191 6.00623 21.5686 6.70157C21.5795 6.75293 21.5798 6.80601 21.5693 6.85748C21.5589 6.90895 21.5379 6.95771 21.5078 7.00072C21.4776 7.04373 21.4389 7.08007 21.3941 7.10747C21.3493 7.13487 21.2993 7.15274 21.2473 7.15997H21.2431L21.1519 7.17248L21.0617 7.18448C20.7759 7.22168 20.4897 7.25644 20.2033 7.28878C19.639 7.3531 19.0739 7.40872 18.5079 7.45566C17.3831 7.54918 16.2562 7.61055 15.127 7.63975C14.5516 7.65505 13.9763 7.66217 13.4013 7.66113C11.1124 7.65933 8.82553 7.5263 6.55188 7.2627C6.30574 7.2335 6.05959 7.20221 5.81344 7.1704C6.00431 7.19491 5.67472 7.15162 5.60797 7.14224C5.45152 7.12033 5.29506 7.09756 5.13861 7.07392C4.61346 6.99517 4.09144 6.89817 3.56733 6.81317C2.9337 6.70887 2.32771 6.76102 1.75458 7.07392C1.28413 7.33136 0.903361 7.72614 0.663078 8.20558C0.415886 8.71665 0.342354 9.2731 0.231796 9.82224C0.121237 10.3714 -0.0508594 10.9622 0.0143284 11.526C0.154613 12.7427 1.00518 13.7314 2.22863 13.9525C3.37959 14.1611 4.5368 14.3301 5.69714 14.474C10.2552 15.0323 14.8601 15.0991 19.4325 14.6733C19.8048 14.6385 20.1767 14.6006 20.548 14.5596C20.6639 14.5468 20.7813 14.5602 20.8914 14.5987C21.0016 14.6372 21.1017 14.6998 21.1845 14.782C21.2673 14.8642 21.3307 14.9639 21.37 15.0737C21.4093 15.1836 21.4235 15.3009 21.4116 15.4169L21.2958 16.5423C21.0625 18.8164 20.8292 21.0903 20.596 23.3641C20.3526 25.7519 20.1077 28.1395 19.8612 30.5269C19.7916 31.1993 19.7221 31.8715 19.6526 32.5436C19.5858 33.2054 19.5764 33.888 19.4507 34.542C19.2526 35.5704 18.5564 36.2019 17.5405 36.433C16.6098 36.6448 15.659 36.756 14.7045 36.7646C13.6464 36.7704 12.5888 36.7234 11.5307 36.7292C10.4011 36.7354 9.01755 36.6311 8.1456 35.7905C7.37951 35.052 7.27365 33.8958 7.16935 32.8961C7.03028 31.5725 6.89243 30.2491 6.75579 28.9259L5.98918 21.568L5.49324 16.8072C5.48489 16.7285 5.47655 16.6508 5.46873 16.5715C5.40927 16.0036 5.0072 15.4477 4.37357 15.4764C3.83121 15.5004 3.21479 15.9614 3.27841 16.5715L3.64607 20.1011L4.40642 27.4021C4.62302 29.4759 4.8391 31.5501 5.05465 33.6247C5.09637 34.022 5.13548 34.4205 5.17929 34.8179C5.41762 36.9894 7.07599 38.1596 9.12967 38.4892C10.3291 38.6822 11.5578 38.7218 12.775 38.7416C14.3353 38.7667 15.9113 38.8267 17.4461 38.544C19.7203 38.1268 21.4267 36.6082 21.6702 34.2526C21.7398 33.5725 21.8093 32.8923 21.8788 32.2119C22.11 29.9618 22.3409 27.7115 22.5714 25.4611L23.3255 18.1079L23.6713 14.7379C23.6885 14.5708 23.759 14.4137 23.8725 14.2898C23.986 14.1659 24.1363 14.0819 24.3012 14.0501C24.9515 13.9233 25.5732 13.7069 26.0357 13.212C26.7721 12.424 26.9187 11.3967 26.6584 10.3609ZM2.19525 11.0879C2.20516 11.0832 2.18691 11.1682 2.17909 11.2079C2.17752 11.1479 2.18065 11.0947 2.19525 11.0879ZM2.25836 11.5761C2.26357 11.5724 2.27921 11.5933 2.29538 11.6183C2.27087 11.5953 2.25523 11.5781 2.25783 11.5761H2.25836ZM2.32041 11.6579C2.34284 11.696 2.35483 11.72 2.32041 11.6579V11.6579ZM2.44505 11.7591H2.44818C2.44818 11.7627 2.45392 11.7664 2.456 11.7701C2.45255 11.766 2.4487 11.7624 2.44453 11.7591H2.44505ZM24.271 11.6079C24.0373 11.83 23.6853 11.9333 23.3375 11.9849C19.4366 12.5638 15.479 12.8569 11.5354 12.7275C8.71299 12.6311 5.92035 12.3176 3.12613 11.9229C2.85234 11.8843 2.55561 11.8342 2.36735 11.6324C2.01273 11.2517 2.18691 10.4851 2.27921 10.0251C2.3637 9.60373 2.52536 9.04207 3.02653 8.9821C3.80878 8.89031 4.71724 9.22042 5.49115 9.33776C6.4229 9.47996 7.35813 9.59382 8.29683 9.67935C12.303 10.0444 16.3765 9.98755 20.3649 9.45354C21.0919 9.35584 21.8163 9.24233 22.538 9.11299C23.181 8.99774 23.8939 8.78132 24.2825 9.44728C24.5489 9.90098 24.5844 10.508 24.5432 11.0207C24.5305 11.244 24.4329 11.4541 24.2705 11.6079H24.271Z" fill="#0D0C22"></path>
</svg>
"""#
}

/// What's New, in English and in French, like the help: `# ` the title, `## ` a section, `- ` an item.
enum WhatsNewText {
    static let en = #"""
# What’s New in Separatron \#(AppModel.installedVersion)

## New in 1.5.2

- **Change the key**: play a song up to 6 semitones higher or lower, at the same speed, with the **Key** button in the toolbar or **Song > Raise Key** and **Lower Key** (⌥⇧⌘↑ and ⌥⇧⌘↓, ⌥⇧⌘0 for the original key). You hear it at once, and the drums keep their sound.
- **The chords follow**, everywhere: the chord lane, the diagrams, the grid, the lyrics and the editor. With a capo, you still see the shapes to play.
- Each song keeps its own key, and its files don't change: the original key is always one click away.
- **Exports in the new key**: the tracks, the mix, Audacity and SoundCraft, or leave them in the original key with a checkbox. The PDFs and the Word document print the change under the title.

## New in 1.5.1

- **Loop checkbox**: Loop is now a checkbox in the bar at the top. Turn it off and the part you chose stays on the time ruler, dimmed, ready to loop again.
- **Right-click the time ruler** to turn the loop on or off, or to clear it. **Playback > Clear Loop** (⇧⌘L) does it too.
- **What a new version brings**: when a new version is out, the message at launch now lists what is new in it.
- **Smoother**: the lyrics, the chords and the chord grid ask less of your computer while the song plays, and the app is ready sooner at launch.
- **More solid**: an export that fails or is cancelled no longer erases the file it was replacing, and cancelling a separation or a download stops its tools for good, even when one of them hangs.
- **Safer**: only secure YouTube links are downloaded, and the names of the files are checked before they are written.
- The app has a **green icon**, to tell it from the version for Windows and Linux.

## New in 1.5.0

- **Split the guitars**: the icon beside the Guitar track (⌥⇧⌘G) makes an **Acoustic** track and an **Electric** track of it. What belongs to neither goes in a third one, Remainder, so nothing is lost.
- You can listen to the song while it works. The icon beside **Guitars** joins them again at any time, and the Guitar track is always kept.
- When a song has only one sort of guitar, Separatron says so and leaves the track as it is.
- **Right-click a track** to rename it, or to take it out of its group (Drums, Guitars) and put it back. Groups can be renamed too, and a double-click on a name also works (⌥⌘N). The names are also used in the exports, Audacity and SoundCraft included.
- **Tuner**: tune your guitar or your ukulele without leaving Separatron (**Tools > Tuner**, ⇧⌘T, or the tuning fork in the toolbar). 16 tunings, the string found for you, and a bell when it is in tune. The microphone is only on while the tuner is open.

"""#

    static let fr = #"""
# Nouveautés de Separatron \#(AppModel.installedVersion)

## Nouveau dans la 1.5.2

- **Changer la tonalité** : jouez un morceau jusqu’à 6 demi-tons plus haut ou plus bas, à la même vitesse, avec le bouton **Tonalité** de la barre d’outils ou **Morceau > Monter la tonalité** et **Baisser la tonalité** (⌥⇧⌘↑ et ⌥⇧⌘↓, ⌥⇧⌘0 pour la tonalité d’origine). Vous l’entendez aussitôt, et la batterie garde sa sonorité.
- **Les accords suivent**, partout : la bande d’accords, les diagrammes, la grille, les paroles et l’éditeur. Avec un capo, vous voyez toujours les formes à jouer.
- Chaque morceau garde sa tonalité, et ses fichiers ne changent pas : la tonalité d’origine est toujours à un clic.
- **Exportations dans la nouvelle tonalité** : les pistes, le mélange, Audacity et SoundCraft, ou dans la tonalité d’origine grâce à une case à cocher. Les PDF et le document Word indiquent le changement sous le titre.

## Nouveau dans la 1.5.1

- **Case Lire en boucle** : la boucle est maintenant une case à cocher dans la barre du haut. Décochez-la : la partie choisie reste sur la règle du temps, estompée, prête à reprendre.
- **Clic droit sur la règle du temps** pour lancer ou arrêter la boucle, ou pour l’effacer. **Lecture > Effacer la boucle** (⇧⌘L) le fait aussi.
- **Ce qu’apporte une nouvelle version** : quand une nouvelle version sort, le message au lancement donne maintenant la liste de ses nouveautés.
- **Plus fluide** : les paroles, les accords et la grille d’accords demandent moins à votre ordinateur pendant la lecture, et l’app est prête plus vite au lancement.
- **Plus solide** : une exportation qui échoue ou que vous annulez n’efface plus le fichier qu’elle remplaçait, et annuler une séparation ou un téléchargement arrête ses outils pour de bon, même quand l’un d’eux se bloque.
- **Plus sûr** : seuls les liens YouTube sécurisés sont téléchargés, et les noms des fichiers sont vérifiés avant d’être écrits.
- L’app a une **icône verte**, pour la distinguer de la version pour Windows et Linux.

## Nouveau dans la 1.5.0

- **Séparer les guitares** : l’icône à côté de la piste Guitare (⌥⇧⌘G) en fait une piste **Acoustique** et une piste **Électrique**. Ce qui n’appartient à aucune des deux va dans une troisième, Reste : rien n’est perdu.
- Vous pouvez écouter le morceau pendant ce temps. L’icône à côté de **Guitares** les réunit à tout moment, et la piste Guitare est toujours gardée.
- Quand un morceau n’a qu’une sorte de guitare, Separatron le dit et laisse la piste telle quelle.
- **Cliquez avec le bouton droit sur une piste** pour la renommer, ou pour la sortir de son groupe (Batterie, Guitares) et l’y remettre. Les groupes peuvent aussi être renommés, et un double-clic sur un nom fonctionne aussi (⌥⌘N). Les noms servent aussi dans les exportations, Audacity et SoundCraft compris.
- **Accordeur** : accordez votre guitare ou votre ukulélé sans quitter Separatron (**Outils > Accordeur**, ⇧⌘T, ou le diapason dans la barre d’outils). 16 accordages, la corde trouvée pour vous, et une cloche quand elle est juste. Le micro n’est ouvert que pendant que l’accordeur est affiché.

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

- **File > Import…** adds audio files (MP3, WAV, AIFF, M4A, FLAC, CAF). You can also drag files onto the window. The import sheet fills in the title and the artist from the file (without a CD's track number in front); change them if needed and choose a preset. The **+** button over the list offers both kinds of import.
- **File > Import from YouTube…** downloads one song from a YouTube or YouTube Music link you paste, then separates it. In Settings > Engine, you can choose the browser whose YouTube session is used, for songs that need an account.
- **View > Sort By**, or the sort button over the list, sorts the songs by date added, title, artist or duration, ascending or descending. Recent always shows the newest songs first.
- The search field over the list finds songs by title or artist. **Edit Song…** changes a song's title and artist; **Delete Song…** removes it, with Undo.

## Separate a song

- The first separation installs the engine (Python and the models). It takes a few minutes, once.
- Three presets: **Fast** (6 tracks, under a minute), **Standard** (6 tracks with better vocals) and **Maximum** (12 tracks: lead and backing vocals, drums in detail).
- **Song > Separate** uses the song's preset; **Separate With** picks another one. One song is separated at a time; the others wait in line. **Cancel Separation** stops it.

## Play and mix the tracks

- The bar at the top plays the song: back to start, play or pause, loop, the playhead, the volume, and the speed (slower or faster without changing the pitch). It stays at the top over the tracks and over the lyrics.
- The volume goes up to 200%: above 100% it amplifies a song recorded too softly. The **level meter** at the right of the tracks shows what you hear: green, yellow near the top, red when it is too loud. In the red, a limiter squeezes the loudest moments so they don't crackle, but the sound loses its punch: lower the volume. The light on top stays red two seconds after; click it to turn it off.
- Each track has its switch (on or off), **S** (solo: only this track), its volume and its pan. The drum parts are grouped under Drums, and can be shown one by one.
- The icon beside the **Guitar** track (or **Track > Split the Guitars…**, ⌥⇧⌘G) splits it into **Acoustic** and **Electric** guitars, with a third track, **Remainder**, for what belongs to neither when it can be heard: together they are the Guitar track again. It takes a few minutes, and you can listen to the song meanwhile. The icon beside **Guitars** joins them again; splitting once more is then immediate. The result depends on the song: two guitars of the same sort stay together.
- **Right-click a track** to rename it, or to take it out of its group (Drums, Guitars): it then has its own row under the group, and the same menu puts it back. A group can be renamed too. A double-click on a track's name also renames it, and **Track** has the same choices (⌥⌘N, ⌥⇧⌘J). A track's name is also used in exports; leave it empty to get its own name back.
- Click or drag on a waveform to move the playhead. Zoom in and out to see a part of the song closely.
- The **Playback** and **Track** menus do all of this from the keyboard.

## Tempo, loop, and metronome

- After a separation, Separatron finds the beats of the song and its tempo, shown in BPM in the bar at the top. Click it to set another tempo: type it, halve or double it, or click **Tap** on the beats. **Use** goes back to the tempo found. **Song > Find Tempo Again** finds it again.
- Drag on the time ruler over the tracks to choose a part to loop: it starts and ends on the beats (hold ⌥ to leave them). Drag its edges to resize it, or grab it on the ruler to move it; the **Loop** checkbox plays it over and over. Turned off, the part stays on the ruler, dimmed, ready to loop again. **I** and **O** set its start and end at the playhead; **Playback > Clear Loop**, or a right-click on the ruler, takes the part away: **Loop** then loops the whole song.
- The **Metronome** track under the others clicks on the beats: its switch, its volume, and its sound (click, wood block, or beep), the first beat of each bar higher. With the tempo found, it follows the band; with a tempo set, it keeps that tempo from the first beat. It keeps time at any speed.
- **Count-In** (**Playback > Count-In**, ⌥⇧⌘B, or its checkbox to the right of the playhead slider) counts 4, 3, 2, 1 with drumsticks before the song starts, a large number over the page. It counts one or two bars at the song's tempo and at the speed you play it, and it has its own volume, both in the small menu beside the checkbox (or under the tempo). Space during the count calls it off.

## Chords

- After a separation, Separatron finds the chords in the tracks without vocals and drums. **Chords** in the toolbar shows them under the tracks; click a chord to go there.
- With the chords shown, **Chord Diagrams**, the box under the tracks (or **View > Show Chord Diagrams**), shows how to play each chord on the guitar as the song plays: the chord playing in the middle, the ones before and after fading on each side. Drag its top edge to make it taller or shorter; click a diagram to go to that chord.
- Click a chord in the row at the bottom to go to it and bring its diagram to the middle. Double-click it there (or **Song > Change Chord…**) to change the chord: search for it (Am7, F#m, D/F#) or choose its root, its kind and its bass, then go from one position on the neck to the next with ← and →. **Save** changes the chord there (or every one like it in the song) and keeps the position for that chord in the song. **Song > Revert to Original Lyrics and Chords…** puts back the chords as found.
- **New Position** and **Edit Position** draw your own position on the diagram: click a string at a fret to put a finger there, again to number it, and click over the nut to leave a string open or mute it. Check **Barre** to hold the strings of a fret with one finger: two dots are enough, the strings between them are held too. Your positions are kept for every song; a position of the app's that you correct shows yours in its place, and **Restore Original** gives it back.
- **Key** in the toolbar (or **Song > Key**) plays the song in another key, up to six semitones higher or lower: every track is transposed as it plays, except the drums, and the chords follow everywhere. The key in brackets is a guess from the chords. It is kept with the song, and nothing in its files changes: **Original Key** brings the recording back. With a capo too, the chords are the shapes to play in the new key. **Export** offers the new key or the original one.
- **Capo** puts a capo on the song: the chords are shown as the shapes you play with the capo on that fret, while the song keeps its pitch. Below 0, down to -4, it is for a guitar tuned lower: at -1, tuned a half step down, an E♭ in the song shows as E.
- **Song > Find Chords Again** finds them again.

## Chord grid

- **Chord Grid** in the toolbar (**View > Chord Grid**, ⌘3) shows the chords in a grid: a box per beat, a line between bars, four bars in a row. A chord is written where it starts; **N.C.** means no chord. The beats are the metronome's, so a tempo you set moves the grid too, and with a capo it shows the shapes you play.
- The beat playing is lit and the grid follows the song. Click a beat to play from there, drag over beats to loop them, and double-click a chord to change it.
- The parts of the song (Intro, Verse, Chorus…) are guessed from the lyrics: the words sung again and again make the chorus. Double-click a cell to change its chord, or to add one on an empty cell; right-click a cell to remove its chord. Right-click a bar (or use **Song > Sections**) to split its section there, change its kind, rename it, or merge it with the section before or after. Click a section's label for the same in a panel, or drag the label to the bar the section should start on. **Edit > Undo** takes a change back; **Guess Sections Again** forgets your changes, after asking.
- **File > Export Chord Grid as PDF** (⌥⌘P, or **PDF** in the toolbar of the Chord Grid) prints the grid with its sections, in one or two columns, at the text size you choose, with a preview.

## Lyrics

- **Lyrics** in the toolbar shows the lyrics with the chords over the words. The line being sung is lit and the view follows the song; click a line to play from there.
- The lyrics come from LRCLIB when the song is known there (Settings > General), otherwise they are heard in the vocals. **Song > Find Lyrics Again** finds them again.
- The button under the lyrics opens the track controls: turn tracks on or off and set their volume without leaving the lyrics.

## Edit the lyrics and chords

- **Edit** (on the Lyrics page) opens the editor. Click a line to type in it; Return cuts a line, Backspace at its start joins it to the one before.
- Click a chord to rename it, move it, or delete it; drag a chord onto any letter. Save keeps the changes.
- **Revert to Original Lyrics and Chords…** brings back the lyrics or the chords as they were found.

## Tuner

- **Tools > Tuner** (⇧⌘T, or the tuning fork in the toolbar) tunes a guitar or a ukulele with your computer's microphone or an audio interface. The song pauses, and the microphone is only on while the tuner is open: nothing is recorded.
- Choose the tuning at the top: standard, drop D, DADGAD, open tunings, a half step down… and four for the ukulele. Play a string: the needle shows how far it is, in cents, and says whether to tighten or loosen it. While it is in tune, the zone in the middle fills up in green, then a bell rings.
- With **Auto**, the tuner finds the string you play. Click a string beside the headstock to stay on it.
- The gear chooses the microphone, the headstock drawn, how close counts as in tune, how long to hold the note, and how fast the needle moves.

## Export

- **Export…** saves the tracks one by one or the mix of the tracks that are on, in WAV, FLAC, or AAC.
- **Export… > Audacity** makes one Audacity project with a track for each, set as in the mixer, and the chords and lyrics as label tracks. Choose **Audacity 3 and 4 (.aup3)**, which both open (Audacity 4 converts it), or **Audacity 4 (.aup4)**. **Export… > SoundCraft** makes a SoundCraft session in a new folder, with the tracks in 32-bit WAV and the chords and lyrics as markers.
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

- **Fichier > Importer…** ajoute des fichiers audio (MP3, WAV, AIFF, M4A, FLAC, CAF). Vous pouvez aussi glisser des fichiers sur la fenêtre. La fenêtre d’importation remplit le titre et l’artiste à partir du fichier (sans le numéro de piste d’un CD au début) ; modifiez-les au besoin et choisissez un préréglage. Le bouton **+** au-dessus de la liste propose les deux sortes d’importation.
- **Fichier > Importer depuis YouTube…** télécharge un morceau à partir d’un lien YouTube ou YouTube Music que vous collez, puis le sépare. Dans Réglages > Moteur, vous pouvez choisir le navigateur dont la session YouTube est utilisée, pour les morceaux qui demandent un compte.
- **Présentation > Trier par**, ou le bouton de tri au-dessus de la liste, trie les morceaux par date d’ajout, titre, artiste ou durée, en ordre croissant ou décroissant. Récents montre toujours les derniers morceaux en premier.
- Le champ de recherche au-dessus de la liste trouve les morceaux par titre ou par artiste. **Modifier le morceau…** change son titre et son artiste ; **Supprimer le morceau…** le retire, avec Annuler.

## Séparer un morceau

- La première séparation installe le moteur (Python et les modèles). Cela prend quelques minutes, une seule fois.
- Trois préréglages : **Rapide** (6 pistes, moins d’une minute), **Standard** (6 pistes avec de meilleures voix) et **Maximum** (12 pistes : voix principale et chœurs, batterie en détail).
- **Morceau > Séparer** utilise le préréglage du morceau ; **Séparer avec** en choisit un autre. Un seul morceau est séparé à la fois ; les autres attendent leur tour. **Annuler la séparation** l’arrête.

## Écouter et mixer les pistes

- La barre du haut fait jouer le morceau : retour au début, lecture ou pause, boucle, la tête de lecture, le volume et la vitesse (plus lent ou plus rapide sans changer la hauteur). Elle reste en haut, au-dessus des pistes comme des paroles.
- Le volume va jusqu’à 200 % : au-dessus de 100 %, il amplifie un morceau enregistré trop bas. Le **vumètre**, à droite des pistes, montre ce que vous entendez : vert, jaune près du haut, rouge quand c’est trop fort. Dans le rouge, un limiteur écrase les moments les plus forts pour qu’ils ne grésillent pas, mais le son perd de sa vigueur : baissez le volume. Le voyant du haut reste rouge deux secondes ; cliquez dessus pour l’éteindre.
- Chaque piste a son interrupteur (active ou non), **S** (solo : seulement cette piste), son volume et son panoramique. Les parties de la batterie sont regroupées sous Batterie et peuvent être affichées une à une.
- L’icône à côté de la piste **Guitare** (ou **Piste > Séparer les guitares…**, ⌥⇧⌘G) la sépare en guitares **Acoustique** et **Électrique**, avec une troisième piste, **Reste**, pour ce qui n’appartient à aucune des deux quand on peut l’entendre : ensemble, elles redonnent la piste Guitare. Cela prend quelques minutes, et vous pouvez écouter le morceau pendant ce temps. L’icône à côté de **Guitares** les réunit ; les séparer de nouveau est ensuite immédiat. Le résultat dépend du morceau : deux guitares de la même sorte restent ensemble.
- **Cliquez avec le bouton droit sur une piste** pour la renommer, ou pour la sortir de son groupe (Batterie, Guitares) : elle a alors sa propre rangée sous le groupe, et le même menu l’y remet. Un groupe peut aussi être renommé. Un double-clic sur le nom d’une piste la renomme aussi, et le menu **Piste** offre les mêmes choix (⌥⌘N, ⌥⇧⌘J). Le nom d’une piste sert aussi dans les exportations ; laissez-le vide pour revenir à son nom d’origine.
- Cliquez ou glissez sur une forme d’onde pour déplacer la tête de lecture. Zoomez pour voir une partie du morceau de près.
- Les menus **Lecture** et **Piste** font tout cela au clavier.

## Tempo, boucle et métronome

- Après une séparation, Separatron trouve les temps du morceau et son tempo, affiché en BPM dans la barre du haut. Cliquez dessus pour choisir un autre tempo : tapez-le, divisez-le ou doublez-le, ou cliquez sur **Taper** au rythme des temps. **Utiliser** revient au tempo trouvé. **Morceau > Trouver le tempo de nouveau** relance la recherche.
- Glissez sur la règle du temps au-dessus des pistes pour choisir une partie à faire jouer en boucle : elle commence et finit sur les temps (maintenez ⌥ pour s’en détacher). Glissez ses bords pour la redimensionner, ou saisissez-la sur la règle pour la déplacer ; la case **Lire en boucle** la fait jouer encore et encore. Décochée, la partie reste sur la règle, estompée, prête à reprendre. **I** et **O** placent son début et sa fin à la tête de lecture ; **Lecture > Effacer la boucle**, ou un clic droit sur la règle, enlève la partie : **Lire en boucle** fait alors boucler tout le morceau.
- La piste **Métronome**, sous les autres, bat les temps : son interrupteur, son volume et son son (clic, bloc de bois ou bip), le premier temps de chaque mesure plus aigu. Avec le tempo trouvé, il suit les musiciens ; avec un tempo choisi, il garde ce tempo à partir du premier temps. Il reste en mesure à toutes les vitesses.
- **Décompte** (**Lecture > Décompte**, ⌥⇧⌘B, ou sa case à droite de la ligne de temps) compte 4, 3, 2, 1 aux baguettes avant le départ du morceau, avec un grand chiffre sur la page. Il compte une ou deux mesures au tempo du morceau et à la vitesse choisie, et il a son propre volume, tous deux dans le petit menu à côté de la case (ou sous le tempo). Espace pendant le décompte l’annule.

## Accords

- Après une séparation, Separatron trouve les accords dans les pistes sans voix ni batterie. **Accords** dans la barre d’outils les affiche sous les pistes ; cliquez sur un accord pour y aller.
- Avec les accords affichés, **Diagrammes d’accords**, la case sous les pistes (ou **Présentation > Afficher les diagrammes d’accords**), montre comment jouer chaque accord à la guitare pendant la lecture : l’accord joué au milieu, les précédents et les suivants qui s’estompent de chaque côté. Tirez son bord du haut pour l’agrandir ou la réduire ; cliquez sur un diagramme pour aller à cet accord.
- Cliquez sur un accord dans la rangée du bas pour y aller et amener son diagramme au milieu. Double-cliquez dessus à cet endroit (ou **Morceau > Changer l’accord…**) pour changer l’accord : cherchez-le (Am7, F#m, D/F#) ou choisissez sa note, sa sorte et sa basse, puis passez d’une position du manche à la suivante avec ← et →. **Enregistrer** change l’accord à cet endroit (ou tous les mêmes accords du morceau) et garde la position de cet accord dans le morceau. **Morceau > Revenir aux paroles et accords d’origine…** remet les accords trouvés.
- **Nouvelle position** et **Modifier la position** dessinent votre propre position sur le diagramme : cliquez sur une corde à une case pour y poser un doigt, encore pour le numéroter, et au-dessus du sillet pour laisser une corde à vide ou la rendre muette. Cochez **Barré** pour tenir les cordes d’une case avec un seul doigt : deux points suffisent, les cordes entre eux sont tenues aussi. Vos positions servent à tous les morceaux ; une position de l’app que vous corrigez affiche la vôtre à sa place, et **Rétablir l’originale** la remet.
- **Tonalité** dans la barre d’outils (ou **Morceau > Tonalité**) joue le morceau dans une autre tonalité, jusqu’à six demi-tons plus haut ou plus bas : chaque piste est transposée pendant la lecture, sauf la batterie, et les accords suivent partout. La tonalité entre parenthèses est estimée à partir des accords. Le réglage est gardé avec le morceau, et ses fichiers ne changent pas : **Tonalité d’origine** rend l’enregistrement. Avec un capo en plus, les accords sont les formes à jouer dans la nouvelle tonalité. **Exporter** propose la nouvelle tonalité ou celle d’origine.
- **Capo** met un capodastre sur le morceau : les accords sont affichés comme les formes à jouer avec le capo sur cette case, et le morceau garde sa hauteur. Sous 0, jusqu’à -4, c’est pour une guitare accordée plus bas : à -1, accordée un demi-ton plus bas, un E♭ du morceau s’affiche E.
- **Morceau > Trouver les accords de nouveau** relance la recherche.

## Grille d’accords

- **Grille d’accords** dans la barre d’outils (**Présentation > Grille d’accords**, ⌘3) affiche les accords en grille : une case par temps, une barre entre les mesures, quatre mesures par ligne. Un accord est écrit là où il commence ; **N.C.** veut dire pas d’accord. Les temps sont ceux du métronome : un tempo que vous fixez déplace aussi la grille, et avec un capo elle montre les formes à jouer.
- Le temps joué est éclairé et la grille suit le morceau. Cliquez sur un temps pour jouer à partir de là, glissez sur des temps pour les jouer en boucle, et double-cliquez sur un accord pour le changer.
- Les parties du morceau (Intro, Couplet, Refrain…) sont devinées à partir des paroles : les mots chantés plusieurs fois font le refrain. Double-cliquez sur une case pour changer son accord, ou pour en ajouter un dans une case vide ; cliquez avec le bouton droit sur une case pour supprimer son accord. Cliquez avec le bouton droit sur une mesure (ou passez par **Morceau > Sections**) pour y diviser sa section, changer son type, la renommer ou la regrouper avec la précédente ou la suivante. Cliquez sur l’étiquette d’une section pour faire de même dans un panneau, ou faites-la glisser jusqu’à la mesure où la section doit commencer. **Édition > Annuler** reprend un changement ; **Deviner les sections à nouveau** oublie vos changements, après confirmation.
- **Fichier > Exporter la grille d’accords en PDF** (⌥⌘P, ou **PDF** dans la barre d’outils de la grille) imprime la grille avec ses sections, sur une ou deux colonnes, à la taille de texte choisie, avec un aperçu.

## Paroles

- **Paroles** dans la barre d’outils affiche les paroles avec les accords au-dessus des mots. La ligne chantée est éclairée et la vue suit le morceau ; cliquez sur une ligne pour jouer à partir de là.
- Les paroles viennent de LRCLIB quand le morceau y est connu (Réglages > Général), sinon elles sont entendues dans les voix. **Morceau > Trouver les paroles de nouveau** relance la recherche.
- Le bouton sous les paroles ouvre les contrôles des pistes : activez ou coupez des pistes et réglez leur volume sans quitter les paroles.

## Modifier les paroles et les accords

- **Modifier** (sur la page des paroles) ouvre l’éditeur. Cliquez sur une ligne pour y écrire ; Retour coupe une ligne, Effacer à son début la joint à la précédente.
- Cliquez sur un accord pour le renommer, le déplacer ou le supprimer ; glissez un accord sur n’importe quelle lettre. Enregistrer garde les changements.
- **Revenir aux paroles et accords d’origine…** remet les paroles ou les accords tels qu’ils ont été trouvés.

## Accordeur

- **Outils > Accordeur** (⇧⌘T, ou le diapason dans la barre d’outils) accorde une guitare ou un ukulélé avec le micro de l’ordinateur ou une interface audio. Le morceau se met en pause, et le micro n’est ouvert que pendant que l’accordeur est affiché : rien n’est enregistré.
- Choisissez l’accordage en haut : standard, drop D, DADGAD, accordages ouverts, un demi-ton plus bas… et quatre pour le ukulélé. Jouez une corde : l’aiguille montre l’écart, en cents, et l’accordeur dit s’il faut tendre ou détendre la corde. Quand elle est juste, la zone du milieu se remplit en vert, puis une cloche sonne.
- Avec **Auto**, l’accordeur trouve la corde que vous jouez. Cliquez sur une corde à côté de la tête pour rester sur elle.
- La roue dentée choisit le micro, la tête dessinée, la précision demandée, la durée à tenir la note et la vitesse de l’aiguille.

## Exporter

- **Exporter…** enregistre les pistes une à une ou le mixage des pistes actives, en WAV, FLAC ou AAC.
- **Exporter… > Audacity** crée un projet Audacity avec une piste pour chacune, réglée comme dans le mélangeur, et les accords et les paroles en pistes d’étiquettes. Choisissez **Audacity 3 et 4 (.aup3)**, que les deux ouvrent (Audacity 4 le convertit), ou **Audacity 4 (.aup4)**. **Exporter… > SoundCraft** crée une session SoundCraft dans un nouveau dossier, avec les pistes en WAV 32 bits et les accords et les paroles en marqueurs.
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
            .init(action: "Export Chord Grid as PDF…", keys: "⌥⌘P"),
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
            .init(action: "Change Chord…", keys: "⌥⌘G"),
            .init(action: "Raise Key", keys: "⌥⇧⌘↑"),
            .init(action: "Lower Key", keys: "⌥⇧⌘↓"),
            .init(action: "Original Key", keys: "⌥⇧⌘0"),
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
            .init(action: "Count-In", keys: "⌥⇧⌘B"),
        ]),
        Group(menu: String(localized: "Track"), items: [
            .init(action: "Previous Track", keys: "⌥↑"),
            .init(action: "Next Track", keys: "⌥↓"),
            .init(action: "Track On", keys: "M"),
            .init(action: "Solo Track", keys: "S"),
            .init(action: "Rename Track…", keys: "⌥⌘N"),
            .init(action: "Take Track Out of Group", keys: "⌥⇧⌘J"),
            .init(action: "Split the Guitars…", keys: "⌥⇧⌘G"),
            .init(action: "Show Guitar Tracks", keys: "⇧⌘J"),
            .init(action: "Show Drum Tracks", keys: "⇧⌘D"),
            .init(action: "Drum Tracks On", keys: "⌥⇧⌘D"),
            .init(action: "Turn All Tracks Off", keys: "⌥⇧⌘M"),
            .init(action: "Turn All Tracks On", keys: "⇧⌘M"),
        ]),
        Group(menu: String(localized: "menu.view", defaultValue: "View"), items: [
            .init(action: "Tracks", keys: "⌘1"),
            .init(action: "Lyrics", keys: "⌘2"),
            .init(action: "Chord Grid", keys: "⌘3"),
            .init(action: "Track Controls", keys: "⌘T"),
            .init(action: "Show Chords", keys: "⇧⌘K"),
            .init(action: "Show Chord Diagrams", keys: "⇧⌘G"),
            .init(action: "Zoom In", keys: "⌘+"),
            .init(action: "Zoom Out", keys: "⌘-"),
            .init(action: "Show Whole Song", keys: "⌘0"),
            .init(action: "Show Inspector", keys: "⌥⌘I"),
        ]),
        Group(menu: String(localized: "Tools"), items: [
            .init(action: "Tuner", keys: "⇧⌘T"),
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
        CommandGroup(replacing: .appInfo) {
            Button("About Separatron") { openWindow(id: "about") }
        }
    }
}
