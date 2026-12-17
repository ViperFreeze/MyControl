package fr.axel.mycontrol

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import java.net.HttpURLConnection
import java.net.URL
import java.util.TimeZone
import kotlin.math.abs

/**
 * Heure fiable, insensible au changement d'heure manuel.
 *
 * Le code de désactivation n'est donné qu'entre 4h et 5h : si cette heure
 * venait de l'horloge du téléphone, il suffirait de l'avancer. Ici, l'heure
 * ne vient JAMAIS de l'horloge réglable :
 *   1. Un « repère » est mesuré sur Internet (en-tête Date de grands sites en
 *      HTTPS : impossible à falsifier, et Android refuse les certificats
 *      ajoutés par l'utilisateur), associé au chronomètre interne
 *      (elapsedRealtime), qui ne se règle pas. Heure = repère + temps écoulé.
 *      Le repère vaut jusqu'au prochain redémarrage.
 *   2. Sinon (Android 13+) : l'horloge réseau d'Android (NTP / opérateur),
 *      elle aussi indépendante de l'heure réglée à la main.
 *   3. Sinon : heure inconnue -> le code n'est pas donné (connexion requise).
 *
 * Le fuseau est figé sur Paris : changer de fuseau dans les réglages ne sert
 * à rien non plus.
 */
object HeureFiable {
    private const val FICHIER = "heure_fiable"

    /** Fuseau utilisé pour le créneau 4h-5h, quel que soit celui du téléphone. */
    val PARIS: TimeZone = TimeZone.getTimeZone("Europe/Paris")

    /** Au-delà de cet écart avec l'heure fiable, l'horloge a été changée à la main. */
    const val ECART_MAX_MS = 2 * 60_000L

    /** Un repère plus vieux que ça est remesuré dès que possible (dérive du chronomètre). */
    private const val AGE_MAX_REPERE_MS = 6 * 3_600_000L
    private const val INTERVALLE_MIN_MS = 60_000L

    private val SOURCES = listOf(
        "https://www.google.com/generate_204",
        "https://www.cloudflare.com/",
        "https://www.microsoft.com/",
        "https://github.com/",
    )

    @Volatile private var synchroEnCours = false
    @Volatile private var derniereTentative = -INTERVALLE_MIN_MS

    private fun prefs(c: Context) = c.getSharedPreferences(FICHIER, Context.MODE_PRIVATE)

    private fun nbDemarrages(c: Context) =
        Settings.Global.getInt(c.contentResolver, Settings.Global.BOOT_COUNT, -1)

    /** Heure UTC fiable en ms, ou null si elle ne peut pas être vérifiée. Aucun accès réseau ici. */
    fun maintenant(c: Context): Long? {
        repere(c)?.let { return it }
        if (Build.VERSION.SDK_INT >= 33) {
            try { return SystemClock.currentNetworkTimeClock().millis() } catch (_: Exception) {}
        }
        return null
    }

    private fun repere(c: Context): Long? {
        val p = prefs(c)
        if (!p.contains("utc") || p.getInt("boot", -2) != nbDemarrages(c)) return null
        val chrono = p.getLong("chrono", 0)
        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant < chrono) return null   // chronomètre remis à zéro : redémarrage
        return p.getLong("utc", 0) + (maintenant - chrono)
    }

    private fun repereRecent(c: Context): Boolean {
        val p = prefs(c)
        return repere(c) != null &&
            SystemClock.elapsedRealtime() - p.getLong("chrono", 0) < AGE_MAX_REPERE_MS
    }

    /**
     * L'horloge du téléphone a-t-elle été changée à la main ?
     * null = impossible à dire (pas d'heure fiable).
     */
    fun horlogeTrafiquee(c: Context): Boolean? =
        maintenant(c)?.let { abs(System.currentTimeMillis() - it) > ECART_MAX_MS }

    /**
     * Mesure un nouveau repère sur Internet (en arrière-plan). [fini] est appelé
     * sur le fil principal, avec true si l'heure fiable est connue.
     * [forcer] : remesure même si le repère est récent (après un changement d'heure).
     */
    fun synchroniser(c: Context, forcer: Boolean = false, fini: ((Boolean) -> Unit)? = null) {
        val app = c.applicationContext
        val principal = Handler(Looper.getMainLooper())
        val t = SystemClock.elapsedRealtime()
        if (synchroEnCours || (!forcer && repereRecent(app)) || t - derniereTentative < INTERVALLE_MIN_MS && !forcer) {
            fini?.let { f -> principal.post { f(maintenant(app) != null) } }
            return
        }
        synchroEnCours = true
        derniereTentative = t
        Thread {
            try {
                val mesure = mesurer()
                if (mesure != null) {
                    prefs(app).edit()
                        .putLong("utc", mesure.first)
                        .putLong("chrono", mesure.second)
                        .putInt("boot", nbDemarrages(app))
                        .apply()
                }
            } finally {
                synchroEnCours = false
            }
            fini?.let { f -> principal.post { f(maintenant(app) != null) } }
        }.start()
    }

    /** (heure UTC, chronomètre au même instant), ou null. Deux sites concordants préférés. */
    private fun mesurer(): Pair<Long, Long>? {
        val vues = ArrayList<Pair<Long, Long>>()
        for (url in SOURCES) {
            val m = lireDate(url) ?: continue
            for (v in vues) {
                // Compare les deux mesures ramenées au même instant du chronomètre.
                if (abs((m.first - m.second) - (v.first - v.second)) <= ECART_MAX_MS) return m
            }
            vues += m
        }
        return vues.firstOrNull()
    }

    private fun lireDate(url: String): Pair<Long, Long>? {
        var conn: HttpURLConnection? = null
        return try {
            val avant = SystemClock.elapsedRealtime()
            conn = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "HEAD"
                instanceFollowRedirects = false
                useCaches = false
                connectTimeout = 8_000
                readTimeout = 8_000
                setRequestProperty("User-Agent", "MyControl")
            }
            conn.responseCode
            val apres = SystemClock.elapsedRealtime()
            val date = conn.date   // en-tête Date, 0 s'il manque
            if (date <= 0L) null else Pair(date, (avant + apres) / 2)
        } catch (_: Exception) {
            null
        } finally {
            conn?.disconnect()
        }
    }
}
