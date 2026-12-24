package fr.axel.mycontrol

import java.util.Locale

/**
 * Sites interdits dans Chrome, reconnus par leur NOM quelle que soit
 * l'extension ou le sous-domaine : « tube8 » bloque tube8.com, www.tube8.fr,
 * m.tube8.net… mais pas une recherche Google contenant ce mot.
 */
object Sites {

    /** Figés dans l'APK : detection.json (« sites_bloques ») peut seulement en ajouter. */
    val BASE = setOf("tube8", "toonfr")

    /** Nom d'hôte affiché dans la barre d'adresse, ou null si ce n'est pas une adresse. */
    fun hote(barre: CharSequence?): String? {
        var t = barre?.toString()?.trim()?.lowercase(Locale.ROOT) ?: return null
        t = t.removePrefix("view-source:").substringAfter("://")
        t = t.substringBefore('/').substringBefore('?').substringBefore('#')
            .substringAfterLast('@').substringBefore(':').trimEnd('.')
        if (!t.contains('.') || t.any { it.isWhitespace() }) return null
        return t
    }

    fun estInterdit(barre: CharSequence?, interdits: Set<String>): Boolean {
        val h = hote(barre) ?: return false
        // Nom simple (« tube8 ») : une des parties de l'adresse.
        // Domaine complet (« exemple.com ») : ce domaine et ses sous-domaines.
        val parties = h.split('.').dropLast(1)
        return interdits.any { if ('.' in it) h == it || h.endsWith(".$it") else it in parties }
    }
}
