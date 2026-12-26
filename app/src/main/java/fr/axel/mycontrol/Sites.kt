package fr.axel.mycontrol

import android.content.Context
import java.nio.ByteBuffer
import java.util.Locale

/**
 * Sites interdits dans Chrome :
 *  - par leur NOM, quelle que soit l'extension ou le sous-domaine (« tube8 »
 *    bloque tube8.com, www.tube8.fr… mais pas une recherche Google de ce mot) ;
 *  - sites pornographiques : extension dédiée (.xxx…), mot sans équivoque dans
 *    l'adresse, ou présence dans une liste publique d'environ 47 000 domaines
 *    (assets/sites_adultes.bin, voir outils/generer_sites_adultes.py).
 */
object Sites {

    /** Figés dans l'APK : detection.json (« sites_bloques ») peut seulement en ajouter. */
    val BASE = setOf("tube8", "toonfr")

    private val EXTENSIONS_ADULTES = setOf("xxx", "porn", "sex", "adult")

    /** « porn » sauf Pornic et Pornichet, qui sont des villes. */
    private val MOTS_ADULTES = Regex(
        "porn(?!ic(?:het)?(?![a-z]))|xxx|hentai|xvideo|xnxx|xhamster|redtube|chaturbate|onlyfans|" +
            "brazzers|spankbang|stripchat|bongacams|livejasmin|camgirl|sexcam|rule34"
    )

    /** Empreintes triées des domaines de la liste ; vide tant qu'elle n'est pas chargée. */
    @Volatile private var adultes = LongArray(0)

    /** À appeler hors du fil principal. Sans la liste, extensions et mots restent actifs. */
    fun charger(contexte: Context) {
        if (adultes.isNotEmpty()) return
        try {
            charger(contexte.assets.open("sites_adultes.bin").use { it.readBytes() })
        } catch (_: Exception) {}
    }

    fun charger(octets: ByteArray) {
        val t = LongArray(octets.size / 8)
        ByteBuffer.wrap(octets).asLongBuffer().get(t)
        adultes = t
    }

    /** FNV-1a 64 bits, comme dans outils/generer_sites_adultes.py. */
    private fun empreinte(s: String): Long {
        var x = -0x340d631b7bdddcdbL
        for (c in s) x = (x xor c.code.toLong()) * 0x100000001b3L
        return x
    }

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
        return interdits.any { if ('.' in it) h == it || h.endsWith(".$it") else it in parties } ||
            estAdulte(h)
    }

    private fun estAdulte(hote: String): Boolean {
        if (hote.substringAfterLast('.') in EXTENSIONS_ADULTES) return true
        if (MOTS_ADULTES.containsMatchIn(hote)) return true
        // Le domaine lui-même, puis chacun de ses parents.
        val liste = adultes
        var h = hote
        while ('.' in h) {
            if (liste.binarySearch(empreinte(h)) >= 0) return true
            h = h.substringAfter('.')
        }
        return false
    }
}
