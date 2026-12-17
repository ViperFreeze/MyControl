package fr.axel.mycontrol

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import java.util.Calendar
import java.util.TimeZone

/**
 * Verrou « mode Secret » de Samsung Internet.
 *
 * Problème : quand MyControl repère le mode Secret, il renvoie à l'écran
 * d'accueil, mais l'onglet Secret reste ouvert dans Samsung Internet. En y
 * revenant par les applis récentes, on retombe sur une page web normale
 * (sans le texte « Mode Secret activé ») : rien ne permet plus de la
 * reconnaître.
 *
 * Solution : dès que le mode Secret est repéré une fois, Samsung Internet
 * est VERROUILLÉ en entier — chaque retour (récents, icône, lien ouvert par
 * une autre appli) renvoie à l'accueil — jusqu'au prochain créneau 4h-5h
 * du matin, comme le code de désactivation. Chrome reste utilisable.
 *
 * Anti-triche : la fin du verrou est calculée avec le chronomètre interne
 * (elapsedRealtime), et l'heure de départ vient de [HeureFiable] (fuseau de
 * Paris), pas de l'horloge du téléphone qu'on peut régler. Sans heure fiable,
 * le verrou dure au moins [DUREE_SANS_HEURE_MS].
 * Après un redémarrage (chronomètre remis à zéro), le verrou repart de
 * l'heure du redémarrage et dure au moins [DUREE_MIN_MS].
 */
object VerrouSecret {
    private const val FICHIER = "verrou_secret"
    private const val DUREE_MIN_MS = 60 * 60_000L
    private const val DUREE_SANS_HEURE_MS = 6 * 3_600_000L

    /** Paquets de Samsung Internet concernés. */
    val PAQUETS_SAMSUNG = setOf(
        "com.sec.android.app.sbrowser",
        "com.sec.android.app.sbrowser.beta",
        "com.sec.android.app.sbrowser.lite",
    )

    private fun prefs(c: Context) = c.getSharedPreferences(FICHIER, Context.MODE_PRIVATE)

    private fun nbDemarrages(c: Context) =
        Settings.Global.getInt(c.contentResolver, Settings.Global.BOOT_COUNT, -1)

    /** Début du prochain créneau 4h-5h strictement après t. */
    private fun finVerrou(t: Long, tz: TimeZone): Long {
        val cal = Calendar.getInstance(tz).apply {
            timeInMillis = t
            set(Calendar.HOUR_OF_DAY, Securite.HEURE_DEBUT)
            set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
        }
        if (cal.timeInMillis <= t) cal.add(Calendar.DAY_OF_MONTH, 1)
        return cal.timeInMillis
    }

    /** Durée du verrou s'il est posé maintenant : jusqu'au prochain 4h (heure de Paris fiable). */
    private fun dureeDepuisMaintenant(c: Context): Long {
        val fiable = HeureFiable.maintenant(c)
        val t = fiable ?: System.currentTimeMillis()
        val duree = maxOf(finVerrou(t, HeureFiable.PARIS) - t, DUREE_MIN_MS)
        return if (fiable == null) maxOf(duree, DUREE_SANS_HEURE_MS) else duree
    }

    /** Pose (ou prolonge) le verrou à partir de maintenant. */
    fun verrouiller(c: Context) {
        val duree = dureeDepuisMaintenant(c)
        val restant = restantMs(c)
        prefs(c).edit()
            .putLong("chrono", SystemClock.elapsedRealtime())
            .putInt("boot", nbDemarrages(c))
            .putLong("duree", maxOf(duree, restant))
            .apply()
    }

    /** Temps restant avant la levée du verrou (0 = pas de verrou). */
    fun restantMs(c: Context): Long {
        val p = prefs(c)
        if (!p.contains("chrono")) return 0
        val chronoActuel = SystemClock.elapsedRealtime()
        var debut = p.getLong("chrono", 0)
        var duree = p.getLong("duree", 0)
        if (nbDemarrages(c) != p.getInt("boot", -1) || chronoActuel < debut) {
            // Redémarrage : on repart de maintenant, sans jamais raccourcir
            // sous la durée minimale.
            duree = dureeDepuisMaintenant(c)
            debut = chronoActuel
            p.edit().putLong("chrono", debut).putInt("boot", nbDemarrages(c))
                .putLong("duree", duree).apply()
        }
        val restant = debut + duree - chronoActuel
        if (restant <= 0) {
            p.edit().clear().apply()
            return 0
        }
        return restant
    }

    fun actif(c: Context, paquet: String) = paquet in PAQUETS_SAMSUNG && restantMs(c) > 0
}
