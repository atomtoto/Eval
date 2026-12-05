// Generated from Atom-Shared 1.0.8 by Scripts/sync-about-me.py. Do not edit.

package com.atom.eval.about

internal data class AboutMeLink(val label: String, val url: String)

internal data class AboutMeAppLink(val name: String, val description: String, val url: String)

internal object AboutMeContent {
    const val title = "À propos de moi"
    const val greeting = "Salut, moi c'est Atom !"
    val greetingEmoji: String? = "🤟"
    const val introduction = "Je suis étudiant à l'INSA Lyon et la personne derrière Eval."
    const val linksHeader = "Retrouvez-moi en ligne"
    val links = listOf(
        AboutMeLink("Portfolio", "https://atom.craft.me/portfolio-cv"),
        AboutMeLink("GitHub · atomtoto", "https://github.com/atomtoto"),
        AboutMeLink("Instagram · @atom_2jong", "https://www.instagram.com/atom_2jong/"),
        AboutMeLink("Twitter · @atom_2jong", "https://x.com/atom_2jong"),
    )
    const val oneBmsHeader = "One BMS"
    val oneBmsParagraphs = listOf(
    )
    val oneBmsSiteTitle: String? = null
    val oneBmsSiteValue: String? = null
    const val appsHeader = "Mes autres apps"
    val apps = listOf(
        AboutMeAppLink("Better YouTube", "Un client YouTube indépendant avec des commandes de lecture natives, des playlists et des téléchargements hors ligne.", "https://github.com/atomtoto/Better-YouTube"),
        AboutMeAppLink("BMS Pilot", "Surveillez les tensions des cellules, les températures et l’état de la batterie via Bluetooth.", "https://github.com/atomtoto/BMS-Pilot"),
        AboutMeAppLink("Refine", "Analysez et améliorez vos fichiers musicaux sur iPhone, avec une écoute avant et après traitement.", "https://github.com/atomtoto/Refine"),
    )
    const val thanks = "Merci d’essayer Eval. Un rapport de bug, une idée ou quelques mots gentils sont toujours les bienvenus !"
    const val feedback = "Dites bonjour ou partagez une idée"
}
