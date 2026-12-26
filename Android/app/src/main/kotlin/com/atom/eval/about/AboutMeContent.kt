// Generated from Atom-Shared 1.0.15 by Scripts/sync-about-me.py. Do not edit.

package com.atom.eval.about

internal data class AboutMeLink(val label: String, val url: String)

internal data class AboutMeAppLink(val name: String, val description: String, val url: String)

internal data class AboutMeContent(
    val title: String,
    val greeting: String,
    val greetingEmoji: String?,
    val introduction: String,
    val linksHeader: String,
    val links: List<AboutMeLink>,
    val oneBmsHeader: String,
    val oneBmsParagraphs: List<String>,
    val oneBmsSiteTitle: String?,
    val oneBmsSiteValue: String?,
    val appsHeader: String,
    val apps: List<AboutMeAppLink>,
    val thanks: String,
    val feedback: String,
)

/** The page in a language of the app; Atom-Shared has it in English and in French. */
internal fun aboutMeContent(language: String): AboutMeContent =
    if (language == "fr") french else english

private val english by lazy {
    AboutMeContent(
        title = "About Me",
        greeting = "Hi, I'm Atom!",
        greetingEmoji = "🤟",
        introduction = "I'm an INSA Lyon student and the person behind Eval.",
        linksHeader = "Find me online",
        links = listOf(
            AboutMeLink("Portfolio", "https://atom.craft.me/portfolio-cv/en"),
            AboutMeLink("Instagram · @atom_2jong", "https://www.instagram.com/atom_2jong/"),
            AboutMeLink("Twitter · @atom_2jong", "https://x.com/atom_2jong"),
            AboutMeLink("GitHub · atomtoto", "https://github.com/atomtoto"),
        ),
        oneBmsHeader = "One BMS",
        oneBmsParagraphs = listOf(),
        oneBmsSiteTitle = null,
        oneBmsSiteValue = null,
        appsHeader = "My other apps",
        apps = listOf(
            AboutMeAppLink("Better YouTube", "An unofficial YouTube app with native playback controls and playlists.", "https://github.com/atomtoto/Better-YouTube"),
            AboutMeAppLink("BMS Pilot", "Monitor cell voltages, temperatures, and battery status over Bluetooth.", "https://atomtoto.github.io/BMS-Pilot/support.html"),
            AboutMeAppLink("Refine", "Analyse and enhance your music files on your iPhone, with before-and-after listening.", "https://github.com/atomtoto/Refine"),
        ),
        thanks = "Thanks for giving Eval a try. A bug report, an idea, or a few kind words are always welcome!",
        feedback = "Say hello or share an idea",
    )
}

private val french by lazy {
    AboutMeContent(
        title = "À propos de moi",
        greeting = "Salut, moi c'est Atom !",
        greetingEmoji = "🤟",
        introduction = "Je suis étudiant à l'INSA Lyon et la personne derrière Eval.",
        linksHeader = "Mes liens",
        links = listOf(
            AboutMeLink("Portfolio", "https://atom.craft.me/portfolio-cv"),
            AboutMeLink("Instagram · @atom_2jong", "https://www.instagram.com/atom_2jong/"),
            AboutMeLink("Twitter · @atom_2jong", "https://x.com/atom_2jong"),
            AboutMeLink("GitHub · atomtoto", "https://github.com/atomtoto"),
        ),
        oneBmsHeader = "One BMS",
        oneBmsParagraphs = listOf(),
        oneBmsSiteTitle = null,
        oneBmsSiteValue = null,
        appsHeader = "Mes autres apps",
        apps = listOf(
            AboutMeAppLink("Better YouTube", "Un client YouTube indépendant avec des commandes de lecture natives et des playlists.", "https://github.com/atomtoto/Better-YouTube"),
            AboutMeAppLink("BMS Pilot", "Surveillez les tensions des cellules, les températures et l’état de la batterie via Bluetooth.", "https://atomtoto.github.io/BMS-Pilot/support.html"),
            AboutMeAppLink("Refine", "Analysez et améliorez vos fichiers musicaux sur iPhone, avec une écoute avant et après traitement.", "https://github.com/atomtoto/Refine"),
        ),
        thanks = "Merci d’essayer Eval. Un rapport de bug, une idée ou quelques mots gentils sont toujours les bienvenus !",
        feedback = "Dites bonjour ou partagez une idée",
    )
}
