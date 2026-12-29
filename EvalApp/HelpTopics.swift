import Foundation

/// One page of the help, reached from its index or by a search.
struct HelpTopic: Identifiable {
    enum Item {
        case text(LocalizedStringResource)
        /// Lines to type, then what they show.
        case example(String, LocalizedStringResource)
        /// A kind of notation, then its signs.
        case notation(LocalizedStringResource, String)
    }

    let title: LocalizedStringResource
    let symbol: String
    let items: [Item]

    /// The French title, which is the key of its translations.
    var id: String { title.key }
}

struct HelpSection: Identifiable {
    let title: LocalizedStringResource
    let topics: [HelpTopic]

    var id: String { title.key }
}

extension HelpSection {
    static let all = [start, calculate, explore, sheets]

    private static let start = HelpSection(title: "Pour commencer", topics: [
        HelpTopic(title: "Premiers pas", symbol: "graduationcap", items: [
            .text("Écrivez une formule par ligne, dans l’ordre que vous voulez. Une ligne terminée par = affiche sa valeur, qui se met à jour pendant la saisie."),
            .example("m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v² =", "E vaut 1000 J. Changez m ou v : le résultat suit."),
            .text("Laissez un espace entre un nombre et son unité, comme dans 5 m. Entre deux variables, écrivez * : m * v."),
            .text("Touchez une ligne pour la modifier. Maintenez-la pour changer son unité, la tracer, la simplifier, la copier ou la supprimer."),
            .text("Une valeur teintée se règle du doigt : maintenez-la, puis glissez sur la réglette. Tous les résultats suivent."),
            .text("Une ampoule sous une ligne signale une lecture qui n’est peut-être pas celle que vous attendiez. Le bouton en dessous réécrit la ligne.")
        ]),
        HelpTopic(title: "Écrire une formule", symbol: "keyboard", items: [
            .text("Touchez une ligne pour la modifier là où elle se trouve, ou Nouvelle ligne (ou +) pour en ajouter une. Retour valide la ligne et en crée une nouvelle en dessous. La valeur se met à jour pendant la saisie."),
            .text("Au-dessus du clavier, une barre insère =, + − × et des parenthèses à l’endroit du curseur. Son menu Insérer ajoute une fraction, une puissance, une racine, ÷, ², ³, π, deg ou une variable de la feuille, et ouvre Constantes et unités. Le bouton scanner lit une formule sur papier ; Terminé ferme le clavier."),
            .text("Avant iOS 18, la barre insère en fin de ligne."),
            .text("Une note commence par # (titre) ou // (texte secondaire). Les variables peuvent dépendre d’autres variables, et chaque nom se déclare une seule fois."),
            .text("Le nom d’une lettre grecque s’affiche comme cette lettre : theta devient θ, lambda_1 devient λ₁. Les deux façons d’écrire désignent la même variable. Un nom peut aussi porter un prime, comme OA' ou f'."),
            .text("Modifier en texte, dans le menu Actions de la feuille, ouvre toute la feuille dans un seul champ.")
        ]),
        HelpTopic(title: "Écriture mathématique", symbol: "x.squareroot", items: [
            .text("Avec le réglage Écriture mathématique, une ligne se modifie telle qu’elle s’affiche : / fait du terme qui précède le numérateur d’une fraction, et ^ ouvre un exposant."),
            .text("La barre propose =, xⁿ (exposant), √ (racine carrée), ◀ et ▶ pour déplacer le curseur. Son menu Insérer ajoute une fraction, une racine n-ième, ², ⁻¹, ×, π ou une variable, et fait monter ou descendre le curseur."),
            .text("Touchez la formule pour placer le curseur, ou maintenez la barre d’espace pour le déplacer comme avec un trackpad. Un cadre pointillé marque une case vide. L’effacement entre dans une fraction ou une racine, puis la défait quand elle est vide.")
        ]),
        HelpTopic(title: "Afficher un résultat", symbol: "equal.circle", items: [
            .example("m = 80 kg\nv = 5 m/s\nE = 0,5 * m * v²\nE =\nm * v =", "Une ligne terminée par = affiche sa valeur sur la même ligne : E = 1000 J, et m * v = 400 kg·m·s⁻¹. Écrire E = 0,5 * m * v² = définit E et affiche sa valeur d’un seul coup."),
            .text("Une ligne avec une conversion (→ km/h) ou une inconnue (v = ? m/s) affiche toujours sa valeur. Une égalité (==) affiche son verdict. Les autres lignes sont calculées sans afficher de valeur ; leurs erreurs restent signalées sous la ligne."),
            .text("Touchez une valeur affichée pour la copier, la partager, changer son unité ou la tracer.")
        ])
    ])

    private static let calculate = HelpSection(title: "Calculer", topics: [
        HelpTopic(title: "Valeurs et unités", symbol: "ruler", items: [
            .example("v = 72 km/h\nt = 2 s\nv * t =", "Les unités sont converties en SI : le résultat est 40 m."),
            .text("La virgule et le point sont acceptés pour les décimales, et les milliers peuvent être séparés : 2 500,5. La notation scientifique s’écrit 1,5e-3 ou 1,5 × 10^-3. Les noms et les symboles respectent les majuscules."),
            .text("Séparez la valeur et son unité par un espace : 5 m est toujours une longueur, alors que 5m vaut 5 fois m si la feuille déclare m. N’espacez pas les opérateurs d’une unité composée : 2 kg*m/s²."),
            .text("Une valeur sans unité est sans dimension. Pour vérifier une formule physique, attribuez les unités aux grandeurs concernées."),
            .text("Eval connaît aussi atm, Torr, mmHg, mbar, hPa, cal, kcal, Wh, kWh, Ah, Å, ly, pc, ft, pouce, mi, ha, Da, lb, oz, tonne, jour, semaine, an, mph, nœud, tr, rpm, %, ppm, ml, cl, kohm… La liste complète se trouve dans Références › Unités."),
            .text("Les noms t, d, a, u, j, in, kn, psi et G ne sont pas des unités : vous pouvez les utiliser comme variables. Pour ces unités, écrivez leur nom : 2 tonnes, 3 jours, 5 pouces, 10 nœuds. Si Eval lit un symbole non déclaré comme une unité (par exemple T comme tesla), il le signale dans Symboles lus comme des unités ; déclarez-le pour en faire une variable.")
        ]),
        HelpTopic(title: "Durées et températures", symbol: "clock", items: [
            .example("d = 1 h 30 min\nd → min", "Une durée s’écrit comme elle se dit : 1 h 30 min, 1h30 ou 2 min 15 s. Ici, d vaut 90 min. Une longueur aussi : 5 m 20 cm."),
            .example("T = 20 °C\nT → °F", "Une température s’écrit en degrés Celsius (°C) ou Fahrenheit (°F), ou en kelvins (K). Ici, le résultat est 68 °F. Les calculs se font en kelvins."),
            .text("Un écart de température n’est pas une température : 5 °C d’écart valent 5 K. Nommez-le ΔT ou dT, ou soustrayez deux températures : Eval le lit alors comme un écart.")
        ]),
        HelpTopic(title: "Convertir l’affichage", symbol: "arrow.left.arrow.right", items: [
            .example("v = 20 m/s → km/h", "Écrit à la fin de la ligne, → (ou ->) convertit le résultat : 72 km/h. Les variables restent en SI."),
            .example("m_e*c^2 -> MeV", "Le résultat s’affiche en 0,510999 MeV."),
            .text("Maintenez une ligne, ou touchez sa valeur, et choisissez Afficher en : Eval écrit la flèche pour vous. Unités SI la retire. Le résultat et la valeur copiée suivent l’unité choisie."),
            .text("Une fréquence en s⁻¹ s’affiche s⁻¹ ; choisissez → Hz, → rad/s ou → tr/min selon l’usage. Les cibles sont des unités ou des constantes, jamais des variables de la feuille : m, h et g désignent donc le mètre, l’heure et le gramme.")
        ]),
        HelpTopic(title: "Avertissements et corrections", symbol: "lightbulb", items: [
            .text("Quand une ligne peut se lire de deux façons, Eval la calcule et explique en dessous comment il l’a lue. Un bouton la réécrit autrement ; Annuler rétablit la vôtre."),
            .example("m = 80 kg\nv = 5 m/s\nE = 0,5 m v² =", "0,5 m se lit 0,5 mètre, même si m est une masse ici. Eval le signale et propose 0,5 * m * v²."),
            .example("m = 2 kg\nh = 3 m\nE = mgh =", "Eval lit mgh comme un seul nom et propose m * g * h."),
            .example("theta = 30\nsin(theta) =", "Un angle sans unité est en radians : Eval propose d’écrire sin(theta°)."),
            .text("Un message cite une ligne par son numéro, qui s’affiche alors devant les lignes. Voir la ligne y conduit. Le réglage Numéros de ligne les affiche toujours.")
        ]),
        HelpTopic(title: "Fonctions et opérations", symbol: "function", items: [
            .notation("Arithmétique", "+  −  *  /  ^"),
            .notation("Écriture", "×  ÷  ²  ³  √  ( )  | |"),
            .notation("Racines, exponentielles", "sqrt, cbrt, root, exp, ln, log"),
            .notation("Trigonométrie", "sin, cos, tan, asin, acos, atan, atan2"),
            .notation("Autres", "sinh, cosh, tanh, abs, min, max, floor, ceil, round"),
            .example("sqrt(9 m²) =\nsin(30 deg) =\n2 * pi =", "Les résultats sont 3 m, 0,5 et 6,28319. Les angles sont en radians par défaut ; deg ou ° permet de saisir des degrés. Les fonctions trigonométriques et logarithmiques exigent un argument sans dimension."),
            .text("Les parenthèses sont facultatives après une fonction : sin 30° et ln 2. cos²(x) est le carré de cos(x), et |x| la valeur absolue de x."),
            .example("max(2,5; 3) =", "Une fonction à plusieurs arguments les sépare par un point-virgule, car la virgule est décimale : le résultat est 3. min, max, root(x; n), log(x; base) et atan2(y; x) fonctionnent ainsi."),
            .example("asin(0,5) → °", "Les fonctions trigonométriques inverses renvoient des radians ; → ° affiche 30°."),
            .text("min seul reste la minute : 5 min vaut 300 s. Un nom de fonction peut être une variable (max = 10 m) : c’est un appel seulement suivi de ( comme dans max(a; b)."),
            .example("P = 200 W\nP * 15 % =", "15 % vaut 0,15 : le résultat est 30 W. À l’inverse, 0,15 -> % affiche 15 %."),
            .example("n = 6\nn! =", "La factorielle d’un entier de 0 à 170 : le résultat est 720.")
        ]),
        HelpTopic(title: "Vos fonctions", symbol: "f.cursive", items: [
            .example("f(x) = x² + 1\nf(3) =", "f(x) = … définit une fonction de la feuille. Ici, f(3) vaut 10."),
            .example("A(a; b) = a * b\nA(2 m; 3 m) =", "Plusieurs paramètres se séparent par un point-virgule. Le résultat est 6 m²."),
            .text("Une fonction peut utiliser les variables et les autres fonctions de la feuille. Maintenez la ligne d’une fonction d’une seule variable pour la tracer.")
        ]),
        HelpTopic(title: "Résoudre une équation", symbol: "equal.square", items: [
            .example("3x^2 + 2x - 3 = 0\nx =", "Écrivez l’équation, puis le nom cherché suivi de = : x = affiche (−1 ± √10)/3 ≈ 0,720759 ; −1,38743."),
            .text("Jusqu’au degré 2, les solutions d’un polynôme s’affichent sous forme exacte, puis en décimales ; les autres équations (exp, sin, racines…) se résolvent numériquement. Les unités sont respectées : avec m = 80 kg et 1000 J = 0,5 * m * v^2, v = affiche −5 m·s⁻¹ ; 5 m·s⁻¹. Les autres lignes utilisent la plus petite solution positive."),
            .text("Une seule équation doit contenir le nom cherché, et aucune ligne ne doit le déclarer. S’il porte le nom d’une constante, comme g, écrivez g = ?."),
            .example("E = 1000 J\nm = 80 kg\nv = ? m/s\nE == 0,5 * m * v²", "v = ? m/s déclare une inconnue avec son unité : Eval la calcule. Ici v vaut 5 m/s, avec la note « Autre solution : −5 m/s. », et la relation est vérifiée.")
        ]),
        HelpTopic(title: "Homogénéité physique", symbol: "checkmark.seal", items: [
            .example("2 m + 3 s", "Une longueur et une durée ne peuvent pas être additionnées : Eval signale des dimensions incompatibles."),
            .example("F == m * a\nF = 14,4 N\nm = 2 kg\na = 7,2 m/s²", "== compare les dimensions et les valeurs des deux membres. Cette relation est homogène et ses valeurs sont égales."),
            .text("Le signe = déclare une variable lorsque le membre de gauche est un nom. Utilisez == pour vérifier une égalité (≠ n’existe pas).")
        ])
    ])

    private static let explore = HelpSection(title: "Explorer", topics: [
        HelpTopic(title: "Ajuster une variable en glissant", symbol: "slider.horizontal.3", items: [
            .text("Dans a = 7,2 m/s², la valeur est teintée. Maintenez-la : sa réglette apparaît. Glissez vers la gauche pour augmenter la valeur, vers la droite pour la diminuer ; touchez en dehors pour la fermer."),
            .text("La réglette n’a pas de bornes et passe par zéro. Son pas suit la précision saisie : 6 avance de 1, 8,2 de 0,1 et 8,25 de 0,01."),
            .text("Son bouton de réglage choisit un pas manuel et l’intervalle du graphique, sauvegardés avec la feuille."),
            .text("Les variables calculées, comme E = 0,5 * m * v², se modifient en touchant leur ligne. Leurs valeurs suivent automatiquement celles des variables ajustées.")
        ]),
        HelpTopic(title: "Tracer un résultat", symbol: "chart.xyaxis.line", items: [
            .text("Maintenez une ligne calculée et choisissez Tracer en fonction de, puis une variable dont elle dépend. Touchez le graphique pour lire une valeur, pincez-le pour zoomer."),
            .text("De et À règlent l’intervalle, qui reste sauvegardé avec une variable déclarée. Autres courbes ajoute jusqu’à trois résultats de même dimension."),
            .text("Une ligne comme y = 2·x, où x n’est pas déclaré, se trace aussi, de même qu’une fonction f(x) = …. Un calcul impossible laisse un trou dans la courbe. Rien n’est ajouté à la feuille.")
        ]),
        HelpTopic(title: "Simplifier une formule", symbol: "wand.and.sparkles", items: [
            .example("E = 0,5 * m * v^2 * 2 / m", "Maintenez la ligne : sa forme simplifiée, E = v², apparaît au-dessus du menu. Touchez Simplifier pour réécrire la ligne ; Annuler la rétablit."),
            .text("Eval calcule les nombres exactement, regroupe les termes semblables (2x + 3x → 5x), simplifie les facteurs communs, fusionne les puissances, réduit les racines (√12 → 2√3) et les fractions (x² − 1)/(x − 1) → x + 1, et développe quand le résultat est plus court. Une formule déjà simple n’affiche pas de proposition.")
        ]),
        HelpTopic(title: "Scanner une formule", symbol: "text.viewfinder", items: [
            .text("Maintenez + et choisissez Scanner une formule, ou touchez le bouton scanner au-dessus du clavier. Ajustez le cadre à la formule, pincez pour zoomer, puis prenez la photo. Le bouton Photos lit une photo de votre photothèque."),
            .text("Seul le contenu du cadre est lu, sur l’appareil. Les lignes lues vont à la fin de la feuille, ou sous la ligne en cours de saisie."),
            .text("Avec Apple Intelligence (iOS 27), le modèle de l’appareil lit l’image. Sans lui, la lecture est moins fiable : vous comparez les lignes avec la photo avant de les ajouter."),
            .text("Sur iPad, l’Apple Pencil écrit directement dans une ligne grâce à Griffonner.")
        ]),
        HelpTopic(title: "Constantes reconnues", symbol: "book.pages", items: [
            .example("h * c / lambda =\nlambda = 550 nm", "h et c sont reconnus et leurs valeurs apparaissent dans « Constantes reconnues ». Le résultat est 3,61172 × 10⁻¹⁹ J."),
            .text("L’onglet Références contient les constantes de physique, de chimie, d’astronomie et de mathématiques, ainsi que les unités. Basculez entre Constantes et Unités, filtrez par Domaine ou cherchez un nom, un symbole ou un identifiant de saisie."),
            .text("Touchez une constante pour consulter sa valeur, sa nature et sa source. Glissez une ligne vers la droite, ou maintenez-la, pour Ajouter à la feuille ou copier sa valeur. Le champ Saisie indique le nom à utiliser dans une formule, par exemple N_A pour la constante d’Avogadro."),
            .text("Références reste ouvert après un ajout : Voir, dans le message du bas, conduit à la ligne ajoutée."),
            .text("Exacte indique une valeur définie ou dérivée d’une définition ; Mesurée indique une valeur expérimentale ; Conventionnelle indique une valeur de référence adoptée, qui peut différer d’une valeur locale ou observée. Les valeurs sont disponibles hors ligne."),
            .text("Vous pouvez remplacer une constante en déclarant vous-même son identifiant dans la feuille. Les symboles respectent la casse : g est la pesanteur standard, G est la constante gravitationnelle. Si e n’est pas déclaré, il désigne la charge élémentaire : pour l’exponentielle, écrivez exp(x).")
        ])
    ])

    private static let sheets = HelpSection(title: "Vos feuilles", topics: [
        HelpTopic(title: "Organiser les feuilles", symbol: "folder", items: [
            .text("La liste Feuilles se trie par date ou par titre, dans son menu ; le champ de recherche trouve un titre ou une formule. Sans titre choisi, une feuille porte le nom de sa première note."),
            .text("Nouvelle feuille (⌘N avec un clavier) crée une feuille vide. Nouvelle à partir d’un exemple propose des feuilles de mécanique, d’électricité, d’optique, de thermodynamique, de physique quantique, d’astronomie et de méthode : un exemple s’ouvre toujours dans une nouvelle feuille, sans remplacer votre travail."),
            .text("Maintenez une feuille pour la renommer, la dupliquer, la déplacer dans un dossier, la partager ou la supprimer. Sélectionner des feuilles, dans le menu de la liste, en traite plusieurs à la fois."),
            .text("Pour renommer la feuille ouverte, touchez son titre en haut de l’écran, puis Renommer."),
            .text("À partir d’iOS 26, avec Apple Intelligence, une feuille sans titre ni note # reçoit un nom d’après son contenu la première fois que vous la quittez, par exemple « Chute libre ». Tout se passe sur l’appareil. Le réglage Nommer les feuilles automatiquement le désactive.")
        ]),
        HelpTopic(title: "Conserver et retrouver", symbol: "externaldrive", items: [
            .text("Chaque feuille est enregistrée sur cet appareil à mesure que vous écrivez. Si l’enregistrement échoue, par manque de place, la liste le signale et Eval réessaie."),
            .text("Une feuille supprimée reste 30 jours dans Supprimées récemment, dans le menu de la liste, d’où vous pouvez la restaurer. Le contenu d’une feuille effacée y est gardé aussi."),
            .text("Exporter toutes les feuilles crée un fichier à garder ou à envoyer. Importer des feuilles… le relit sans jamais remplacer une feuille, et accepte aussi un fichier texte, une formule par ligne."),
            .text("Si iCloud est activé pour Eval, vos feuilles sont les mêmes sur votre iPhone et votre iPad. Quand une feuille a été modifiée sur deux appareils à la fois, la version la plus récente reste et l’autre va dans Supprimées récemment. Sans iCloud, les feuilles font partie de la sauvegarde de l’appareil, et l’export les passe sur un autre.")
        ]),
        HelpTopic(title: "Annuler, réorganiser, copier", symbol: "arrow.uturn.backward", items: [
            .text("Annuler et Rétablir, dans le menu Actions de la feuille, défont une suppression, un ajout, une modification, un déplacement ou un réglage de réglette (un geste entier est une seule étape). Si la même feuille a été modifiée dans une autre fenêtre, l’annulation est refusée plutôt que d’effacer cette modification. Toute la saisie d’une ligne, du toucher à la sortie de la ligne, est une seule étape. Pendant la saisie, ⌘Z et le geste d’annulation ne concernent que le texte de la ligne."),
            .text("Choisissez Réorganiser dans le menu Actions de la feuille pour déplacer des lignes avec leur poignée ou les supprimer ; les réglettes sont alors indisponibles. Touchez Terminé pour finir. Glissez une ligne vers la gauche pour la supprimer. L’ordre des lignes n’influe pas sur le calcul."),
            .text("Maintenez une ligne pour Copier la valeur (1000 J), Copier la ligne (E = 1000 J), Copier la formule, Partager le résultat, Dupliquer, Modifier ou Supprimer. La valeur copiée suit l’unité affichée. La copie d’une ligne s’ouvre en modification : une déclaration copiée doit recevoir un autre nom."),
            .text("Partager la feuille ajoute les valeurs affichées en notes # valeur ; Partager sans les résultats envoie la source seule.")
        ]),
        HelpTopic(title: "Réglages", symbol: "gear", items: [
            .text("Les Réglages choisissent la saisie des formules, le nombre de chiffres significatifs, les numéros de ligne, le nom automatique des feuilles, la couleur d’accent, le fond chaud du mode clair et le style de l’icône. Ouvrez-les avec le bouton engrenage de la liste ou dans le menu Actions de la feuille.")
        ]),
        HelpTopic(title: "iPad et accessibilité", symbol: "ipad", items: [
            .text("Sur iPad, chaque fenêtre affiche sa propre feuille, et Références complète celle de sa fenêtre. Raccourcis : ⌘N nouvelle feuille, ⇧⌘N nouvelle ligne, ⌥⌘N nouvelle fenêtre, ⌘F rechercher, ⌘1 et ⌘2 pour changer d’onglet, ⌘, pour les Réglages, ⌘Z pour annuler. Maintenez ⌘ pour afficher la liste."),
            .text("Eval suit la taille de texte choisie dans les réglages de l’appareil. VoiceOver lit les formules comme des expressions mathématiques en français (« E égale 0,5 fois m fois v au carré ») et annonce les résultats avec leurs unités (« 1000 joules »). Sur une déclaration numérique, le geste d’ajustement de VoiceOver change la valeur au pas de la réglette, et l’action Afficher la réglette ouvre la bulle de la réglette.")
        ])
    ])
}
