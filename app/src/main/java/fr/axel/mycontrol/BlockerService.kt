package fr.axel.mycontrol

import android.accessibilityservice.AccessibilityService
import android.app.Notification
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityWindowInfo
import android.widget.Toast
import java.util.ArrayDeque

/**
 * Service d'accessibilité qui surveille uniquement les navigateurs listés
 * dans res/xml/accessibility_config.xml.
 *
 * Deux protections :
 *  1. Clic intercepté : si l'utilisateur appuie sur un bouton/menu
 *     « Navigation privée », « Incognito », « InPrivate », « Mode secret »…
 *     on fait Retour immédiatement.
 *  2. Écran détecté : si un onglet privé est quand même affiché
 *     (page d'accueil privée, badge incognito…), on renvoie à l'écran d'accueil.
 *
 * Et un blocage total (liste blanche) : seul Chrome est autorisé
 * (Samsung Internet est bloqué en entier). Tout autre navigateur — connu, inconnu ou installé plus
 * tard — est refermé dès qu'il s'affiche, y compris quand une autre appli
 * ouvre un lien dedans.
 */
class BlockerService : AccessibilityService() {

    private var dernierBlocageClic = 0L
    private var dernierBlocageEcran = 0L
    private var dernierScan = 0L

    private var dernierBlocageAppli = 0L
    private var dernierCheckMaj = 0L

    private var dernierBlocageReglages = 0L
    private var dernierScanReglages = 0L

    /** Moment où un raccourci « Nouvel onglet privé » a été touché (lanceur…). */
    private var lancementPriveDemande = 0L
    private var dernierBlocageNotif = 0L

    /** Navigateur dont vient l'événement en cours (pour le verrou Samsung). */
    private var navigateurCourant = ""
    private var dernierBlocageVerrou = 0L
    private var dernierToastVerrou = 0L

    /**
     * Ronde de surveillance du verrou Samsung : au retour par les applis
     * récentes, Samsung Internet n'envoie pas toujours d'événement « fenêtre
     * ouverte », et la fenêtre active peut encore être le lanceur pendant
     * l'animation. Tant que le verrou est posé, on regarde donc toutes les
     * 0,5 s si Samsung Internet est à l'écran, sans attendre d'événement.
     */
    private val minuterie = Handler(Looper.getMainLooper())
    private var rondeActive = false
    private val ronde = object : Runnable {
        override fun run() {
            if (VerrouSecret.restantMs(this@BlockerService) <= 0) {
                rondeActive = false
                return
            }
            samsungAffiche()?.let { bloquerSamsungVerrouille() }
            minuterie.postDelayed(this, PERIODE_RONDE_MS)
        }
    }

    /** Sites interdits : vérification groupée, au plus une toutes les 0,4 s. */
    private var verifSitePrevue = false
    private var dernierBlocageSite = 0L
    private val verifSite = Runnable {
        verifSitePrevue = false
        navigateurSurSiteInterdit()?.let { bloquerSite(it) }
    }

    /** Mode diagnostic : dernière capture d'écran (texte) et son contenu. */
    private var derniereCapture = 0L
    private var dernierArbre = ""
    private val versionsNotees = HashSet<String>()

    /** Nouvelle appli installée : on refait la détection des navigateurs. */
    private val recepteurApplis = object : android.content.BroadcastReceiver() {
        override fun onReceive(c: android.content.Context, i: android.content.Intent) {
            Detection.oublierNavigateurs()
        }
    }

    /**
     * Changement d'heure ou de fuseau à la main : l'heure fiable est remesurée,
     * et si l'horloge du téléphone s'en écarte, la demande de désactivation en
     * cours est annulée (le code, lui, ne dépend de toute façon pas de l'horloge).
     */
    private val recepteurHeure = object : android.content.BroadcastReceiver() {
        override fun onReceive(c: android.content.Context, i: android.content.Intent) {
            val service = this@BlockerService
            HeureFiable.synchroniser(service, forcer = true) {
                if (Securite.surChangementHeure(service)) {
                    if (Diagnostic.actif(service)) Diagnostic.noter(service, "→ Heure changée à la main : demande de désactivation annulée")
                    Toast.makeText(service, R.string.toast_heure_trafiquee, Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    /** Tant que l'heure fiable n'est pas connue (hors ligne), on réessaie toutes les 5 min. */
    private val synchroHeure = object : Runnable {
        override fun run() {
            HeureFiable.synchroniser(this@BlockerService) { ok ->
                minuterie.removeCallbacks(this)
                minuterie.postDelayed(this, if (ok) PERIODE_SYNCHRO_OK_MS else PERIODE_SYNCHRO_KO_MS)
            }
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        Thread { Sites.charger(applicationContext) }.start()
        val filtre = android.content.IntentFilter().apply {
            addAction(android.content.Intent.ACTION_PACKAGE_ADDED)
            addAction(android.content.Intent.ACTION_PACKAGE_REPLACED)
            addAction(android.content.Intent.ACTION_PACKAGE_REMOVED)
            addDataScheme("package")
        }
        try {
            if (android.os.Build.VERSION.SDK_INT >= 33) {
                registerReceiver(recepteurApplis, filtre, RECEIVER_EXPORTED)
            } else {
                registerReceiver(recepteurApplis, filtre)
            }
        } catch (_: Exception) {}
        try {
            val filtreHeure = android.content.IntentFilter().apply {
                addAction(android.content.Intent.ACTION_TIME_CHANGED)
                addAction(android.content.Intent.ACTION_TIMEZONE_CHANGED)
            }
            // Diffusions protégées (envoyées par le système uniquement).
            if (android.os.Build.VERSION.SDK_INT >= 33) {
                registerReceiver(recepteurHeure, filtreHeure, RECEIVER_EXPORTED)
            } else {
                registerReceiver(recepteurHeure, filtreHeure)
            }
        } catch (_: Exception) {}
        // Mesure l'heure fiable (Internet) pour le créneau 4h-5h.
        minuterie.post(synchroHeure)
        // Applique le cache et déclenche une mise à jour distante si besoin.
        MiseAJour.planifier(this)
        // Vérifie si une nouvelle version de l'appli existe (et l'installe
        // en silence quand Android le permet).
        MajAppli.verifier(this)
        // Verrou posé avant un redémarrage ou une mise à jour : on reprend la ronde.
        demarrerRonde()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        // Changement de fenêtres (retour par les applis récentes, écran
        // partagé…) : souvent sans nom de paquet, on vérifie directement.
        if (event.eventType == AccessibilityEvent.TYPE_WINDOWS_CHANGED) {
            if (rondeActive) samsungAffiche()?.let { bloquerSamsungVerrouille() }
            return
        }
        val paquet = event.packageName?.toString() ?: return

        // Le service tourne en continu : on en profite pour vérifier les mises
        // à jour de temps en temps (MajAppli limite lui-même à une fois / 6 h).
        val t = SystemClock.elapsedRealtime()
        if (t - dernierCheckMaj > 60 * 60_000L) {
            dernierCheckMaj = t
            MajAppli.verifier(this)
        }

        if (paquet in Detection.PAQUETS_REGLAGES) {
            surveillerReglages(event)
            return
        }
        if (Detection.estBloqueeEnEntier(this, paquet)) {
            surveillerAppliBloquee(event, paquet)
            return
        }
        if (paquet !in Detection.NAVIGATEURS) {
            // Raccourci de l'icône (appui long → « Nouvel onglet privé ») :
            // le navigateur s'ouvrira directement en privé, on le referme dès
            // qu'il apparaît.
            if (event.eventType == AccessibilityEvent.TYPE_VIEW_CLICKED &&
                paquet != packageName && clicLancementPrive(event)
            ) {
                lancementPriveDemande = SystemClock.elapsedRealtime()
            }
            return
        }

        if (event.eventType == AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED) {
            surveillerNotification(event)
            return
        }

        navigateurCourant = paquet

        // Samsung Internet verrouillé (mode Secret vu) : tout retour —
        // applis récentes compris — renvoie à l'accueil.
        if (VerrouSecret.actif(this, paquet)) {
            surveillerVerrouSamsung(event, paquet)
            return
        }

        if (Diagnostic.actif(this)) capturer(event, paquet)

        // Toujours APRÈS l'événement : le dernier changement d'adresse n'est jamais manqué.
        if (paquet in Detection.NAVIGATEURS_AUTORISES) prevoirVerifSite(DELAI_VERIF_SITE_MS)

        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            val maintenant = SystemClock.elapsedRealtime()
            if (maintenant - lancementPriveDemande < 4000) {
                lancementPriveDemande = 0L
                bloquerEcran("ouvert par un raccourci « onglet privé »")
                return
            }
            if (Detection.estActivitePrivee(event.className)) {
                bloquerEcran("activité privée ${event.className}")
                return
            }
        }

        when (event.eventType) {
            AccessibilityEvent.TYPE_VIEW_CLICKED,
            AccessibilityEvent.TYPE_VIEW_LONG_CLICKED ->
                if (clicVersModePrive(event)) bloquerClic()

            // Opera GX : on passe à l'onglet « Privé » du gestionnaire
            // d'onglets en balayant (pas de clic), ou via une barre d'onglets
            // qui ne signale qu'une sélection.
            AccessibilityEvent.TYPE_VIEW_SELECTED ->
                if (selectionVersModePrive(event)) bloquerEcran("onglet Privé sélectionné")
                else scanner(force = true)

            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> scanner(force = true)

            AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED,
            AccessibilityEvent.TYPE_VIEW_SCROLLED -> scanner(force = false)
        }
    }

    /** Les changements de contenu sont très fréquents : on limite les scans. */
    private fun scanner(force: Boolean) {
        val maintenant = SystemClock.elapsedRealtime()
        if (!force && maintenant - dernierScan < 500) return
        dernierScan = maintenant
        ecranPriveAffiche()?.let { bloquerEcran(it) }
    }

    private fun selectionVersModePrive(event: AccessibilityEvent): Boolean {
        val morceaux = mutableListOf<CharSequence?>()
        morceaux.addAll(event.text)
        morceaux.add(event.contentDescription)
        event.source?.let { morceaux.addAll(textesDuNoeud(it, 2)) }
        return morceaux.any { Detection.estOngletPriveSelectionne(it, event.className) }
    }

    /**
     * Textes d'un élément ET de ses enfants : chez Opera GX, le clic est
     * souvent reçu par un conteneur (icône + libellé) dont le libellé
     * « Privé » est dans un enfant.
     */
    private fun textesDuNoeud(noeud: AccessibilityNodeInfo, profondeur: Int): List<CharSequence?> {
        val sortie = mutableListOf<CharSequence?>(noeud.text, noeud.contentDescription)
        if (profondeur > 0) {
            for (i in 0 until minOf(noeud.childCount, 8)) {
                noeud.getChild(i)?.let { sortie.addAll(textesDuNoeud(it, profondeur - 1)) }
            }
        }
        return sortie
    }

    private fun clicVersModePrive(event: AccessibilityEvent): Boolean {
        val morceaux = mutableListOf<CharSequence?>()
        morceaux.addAll(event.text)
        morceaux.add(event.contentDescription)
        event.source?.let { noeud ->
            morceaux.addAll(textesDuNoeud(noeud, 2))
            morceaux.add(noeud.viewIdResourceName)
        }
        return morceaux.any { Detection.estClicPrive(it) }
    }

    private fun clicLancementPrive(event: AccessibilityEvent): Boolean {
        val morceaux = mutableListOf<CharSequence?>()
        morceaux.addAll(event.text)
        morceaux.add(event.contentDescription)
        event.source?.let { noeud ->
            morceaux.add(noeud.text)
            morceaux.add(noeud.contentDescription)
        }
        return morceaux.any { Detection.estLancementPrive(it) }
    }

    /**
     * Brave (comme Chrome, Edge, Vivaldi…) affiche une notification
     * « Fermer tous les onglets privés » dès qu'un onglet privé existe, même
     * en arrière-plan. On déclenche son action : tous les onglets privés sont
     * fermés d'un coup, quel que soit le chemin utilisé pour les ouvrir.
     */
    private fun surveillerNotification(event: AccessibilityEvent) {
        val notif = event.parcelableData as? Notification
        val texte = StringBuilder()
        event.text.forEach { texte.append(it).append(' ') }
        notif?.extras?.let { extras ->
            texte.append(extras.getCharSequence(Notification.EXTRA_TITLE) ?: "").append(' ')
            texte.append(extras.getCharSequence(Notification.EXTRA_TEXT) ?: "").append(' ')
        }
        notif?.actions?.forEach { texte.append(it.title ?: "").append(' ') }
        if (!Detection.estNotifOngletsPrives(texte)) return

        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant - dernierBlocageNotif < 1500) return
        dernierBlocageNotif = maintenant

        // L'intent principal de cette notification ferme les onglets privés ;
        // on tente aussi le bouton d'action s'il y en a un.
        val intents = buildList {
            notif?.contentIntent?.let { add(it) }
            notif?.actions?.forEach { a ->
                if (Detection.estNotifOngletsPrives(a.title)) a.actionIntent?.let { add(it) }
            }
        }
        var ferme = false
        for (pi in intents) {
            try {
                pi.send()
                ferme = true
                break
            } catch (_: Exception) {
                // PendingIntent annulé ou refusé : on essaie le suivant.
            }
        }
        // Si le navigateur est à l'écran, on en sort aussi.
        val auPremierPlan = rootInActiveWindow?.packageName?.toString()
        if (auPremierPlan in Detection.NAVIGATEURS) {
            performGlobalAction(GLOBAL_ACTION_HOME)
            ferme = true
        }
        if (ferme) signaler()
    }

    /** Raison du blocage si un onglet privé est affiché, sinon null. */
    private fun ecranPriveAffiche(): String? {
        val racine = rootInActiveWindow ?: return null
        if (racine.packageName?.toString() !in Detection.NAVIGATEURS) return null

        val file = ArrayDeque<AccessibilityNodeInfo>()
        file.add(racine)
        var visites = 0
        while (file.isNotEmpty() && visites < 600) {
            val noeud = file.poll() ?: break
            visites++
            if (Detection.estIdEcranPrive(noeud.viewIdResourceName))
                return "id ${noeud.viewIdResourceName}"
            if (Detection.estPhraseEcranPrive(noeud.text) ||
                Detection.estPhraseEcranPrive(noeud.contentDescription)
            ) return "texte « ${noeud.text ?: noeud.contentDescription} »"
            // Onglet « Privé » actif dans le gestionnaire d'onglets (Opera GX…).
            // L'état « sélectionné » est parfois porté par le conteneur et le
            // libellé par un enfant (icône + texte) : on regarde les deux.
            if (noeud.isSelected || noeud.isChecked) {
                val libelle = textesDuNoeud(noeud, 1).firstOrNull {
                    Detection.estOngletPriveSelectionne(it, noeud.className)
                }
                if (libelle != null) return "onglet « $libelle » sélectionné"
            }
            for (i in 0 until noeud.childCount) {
                noeud.getChild(i)?.let { file.add(it) }
            }
        }
        return null
    }

    private fun bloquerClic() {
        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant - dernierBlocageClic < 1200) return
        dernierBlocageClic = maintenant
        if (Diagnostic.actif(this)) Diagnostic.noter(this, "→ BLOQUÉ : clic vers le mode privé")
        performGlobalAction(GLOBAL_ACTION_BACK)
        verrouillerSiSamsung()
        signaler()
    }

    private fun bloquerEcran(raison: String = "onglet privé") {
        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant - dernierBlocageEcran < 1500) return
        dernierBlocageEcran = maintenant
        if (Diagnostic.actif(this)) Diagnostic.noter(this, "→ BLOQUÉ : $raison")
        performGlobalAction(GLOBAL_ACTION_BACK)
        performGlobalAction(GLOBAL_ACTION_HOME)
        verrouillerSiSamsung()
        signaler()
    }

    // --- Verrou Samsung Internet (mode Secret) -------------------------------

    /**
     * Le mode Secret laisse son onglet ouvert : on verrouille Samsung Internet
     * pour qu'on ne puisse pas y revenir par les applis récentes.
     */
    private fun verrouillerSiSamsung() {
        if (navigateurCourant !in VerrouSecret.PAQUETS_SAMSUNG) return
        VerrouSecret.verrouiller(this)
        if (Diagnostic.actif(this)) Diagnostic.noter(this, "→ Samsung Internet verrouillé jusqu'à 4h")
        demarrerRonde()
    }

    private fun demarrerRonde() {
        if (rondeActive) return
        if (VerrouSecret.restantMs(this) <= 0) return
        rondeActive = true
        minuterie.postDelayed(ronde, PERIODE_RONDE_MS)
    }

    /**
     * Paquet Samsung Internet s'il est affiché (fenêtre active, ou visible en
     * écran partagé / fenêtre flottante), sinon null.
     */
    private fun samsungAffiche(): String? {
        try {
            for (w in windows) {
                if (w.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
                val p = w.root?.packageName?.toString() ?: continue
                if (p in VerrouSecret.PAQUETS_SAMSUNG) return p
            }
        } catch (_: Exception) {}
        val actif = rootInActiveWindow?.packageName?.toString()
        return actif?.takeIf { it in VerrouSecret.PAQUETS_SAMSUNG }
    }

    private fun surveillerVerrouSamsung(event: AccessibilityEvent, paquet: String) {
        demarrerRonde()
        val auPremierPlan = event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED ||
            samsungAffiche() != null
        if (auPremierPlan) bloquerSamsungVerrouille()
    }

    private fun bloquerSamsungVerrouille() {
        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant - dernierBlocageVerrou < 500) return
        dernierBlocageVerrou = maintenant
        performGlobalAction(GLOBAL_ACTION_HOME)
        // Un seul message toutes les 5 s, même si on renvoie plusieurs fois à l'accueil.
        if (maintenant - dernierToastVerrou > 5000) {
            dernierToastVerrou = maintenant
            if (Diagnostic.actif(this)) Diagnostic.noter(this, "→ BLOQUÉ : Samsung Internet verrouillé (mode Secret)")
            Stats.incrementer(this)
            Toast.makeText(this, R.string.toast_samsung_verrouille, Toast.LENGTH_LONG).show()
        }
    }

    // --- Sites interdits dans Chrome ----------------------------------------

    private fun prevoirVerifSite(delai: Long) {
        if (verifSitePrevue) return
        verifSitePrevue = true
        minuterie.postDelayed(verifSite, delai)
    }

    /** Paquet du navigateur visible (écran partagé compris) affichant un site interdit, sinon null. */
    private fun navigateurSurSiteInterdit(): String? {
        val racines = ArrayList<AccessibilityNodeInfo>()
        try {
            for (w in windows) {
                if (w.type == AccessibilityWindowInfo.TYPE_APPLICATION) w.root?.let { racines.add(it) }
            }
        } catch (_: Exception) {}
        if (racines.isEmpty()) rootInActiveWindow?.let { racines.add(it) }
        for (r in racines) {
            val p = r.packageName?.toString() ?: continue
            if (p !in Detection.NAVIGATEURS_AUTORISES) continue
            // Barre sélectionnée = adresse en cours de frappe : on attend la page.
            val interdit = r.findAccessibilityNodeInfosByViewId("$p:id/url_bar")
                .any { !it.isFocused && Detection.estSiteInterdit(it.text) }
            if (interdit) return p
        }
        return null
    }

    /**
     * 1er blocage : Retour (page précédente). Si le site est encore là ou
     * revient vite (redirection, onglet sans historique), on ouvre un onglet
     * neutre : sinon Chrome se rouvrirait sans cesse sur ce site.
     */
    private fun bloquerSite(paquet: String) {
        val maintenant = SystemClock.elapsedRealtime()
        val recidive = dernierBlocageSite != 0L && maintenant - dernierBlocageSite < RECIDIVE_SITE_MS
        dernierBlocageSite = maintenant
        if (Diagnostic.actif(this)) Diagnostic.noter(this, "→ BLOQUÉ : site interdit")
        if (!recidive) {
            performGlobalAction(GLOBAL_ACTION_BACK)
        } else try {
            startActivity(
                android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(PAGE_NEUTRE))
                    .setPackage(paquet)
                    .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (_: Exception) {
            performGlobalAction(GLOBAL_ACTION_HOME)
        }
        Stats.incrementer(this)
        Toast.makeText(this, R.string.toast_site_interdit, Toast.LENGTH_SHORT).show()
        prevoirVerifSite(DELAI_RECONTROLE_SITE_MS)
    }

    // --- Blocage total (navigateurs hors liste blanche) ----------------------------------

    private fun surveillerAppliBloquee(event: AccessibilityEvent, paquet: String) {
        when (event.eventType) {
            // Ouverture d'une fenêtre de l'appli : blocage immédiat.
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> bloquerAppli(paquet)
            // Changement de contenu : on vérifie que l'appli est bien au
            // premier plan (pas une simple mise à jour en arrière-plan).
            AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED -> {
                val auPremierPlan = rootInActiveWindow?.packageName?.toString()
                if (auPremierPlan == paquet) bloquerAppli(paquet)
            }
        }
    }

    private fun bloquerAppli(paquet: String) {
        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant - dernierBlocageAppli < 1500) return
        dernierBlocageAppli = maintenant
        performGlobalAction(GLOBAL_ACTION_HOME)
        Stats.incrementer(this)
        val message = if (Detection.estAppliInterdite(paquet)) R.string.toast_appli_interdite
            else R.string.toast_appli_bloquee
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    // --- Anti-désactivation ------------------------------------------------

    private fun surveillerReglages(event: AccessibilityEvent) {
        if (!Securite.reglagesProteges(this)) return
        val maintenant = SystemClock.elapsedRealtime()
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED &&
            maintenant - dernierScanReglages < 400
        ) return
        dernierScanReglages = maintenant

        val texte = StringBuilder()
        event.text.forEach { texte.append(it).append(' ') }
        texte.append(event.contentDescription ?: "").append(' ')
        rootInActiveWindow?.let { texte.append(texteDe(it)) }

        val contenu = texte.toString()

        // Mise à jour lancée par MyControl : la fenêtre « Mettre à jour cette
        // appli ? » doit rester accessible. Une désinstallation, elle, reste
        // toujours bloquée.
        if (event.packageName?.toString() in Detection.PAQUETS_INSTALLATEUR &&
            MajAppli.installationEnCours(this) &&
            !Detection.parleDeDesinstallation(contenu)
        ) return

        if (Detection.estEcranReglagesSensible(contenu)) bloquerReglages()
    }

    /** Concatène tout le texte visible d'une fenêtre. */
    private fun texteDe(racine: AccessibilityNodeInfo): String {
        val sb = StringBuilder()
        val file = ArrayDeque<AccessibilityNodeInfo>()
        file.add(racine)
        var visites = 0
        while (file.isNotEmpty() && visites < 800) {
            val noeud = file.poll() ?: break
            visites++
            noeud.text?.let { sb.append(it).append(' ') }
            noeud.contentDescription?.let { sb.append(it).append(' ') }
            for (i in 0 until noeud.childCount) {
                noeud.getChild(i)?.let { file.add(it) }
            }
        }
        return sb.toString()
    }

    private fun bloquerReglages() {
        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant - dernierBlocageReglages < 1200) return
        dernierBlocageReglages = maintenant
        performGlobalAction(GLOBAL_ACTION_BACK)
        performGlobalAction(GLOBAL_ACTION_HOME)
        Toast.makeText(this, R.string.toast_reglage_protege, Toast.LENGTH_LONG).show()
    }

    // --- Mode diagnostic ----------------------------------------------------

    /** Note l'événement et, s'il a changé, le contenu de l'écran du navigateur. */
    private fun capturer(event: AccessibilityEvent, paquet: String) {
        if (versionsNotees.add(paquet)) {
            val version = try {
                packageManager.getPackageInfo(paquet, 0).versionName
            } catch (_: Exception) { "?" }
            Diagnostic.noter(this, "Navigateur $paquet, version $version")
        }
        val type = AccessibilityEvent.eventTypeToString(event.eventType)
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED &&
            event.eventType != AccessibilityEvent.TYPE_VIEW_SCROLLED
        ) {
            val textes = (event.text.toList<CharSequence?>() + listOf(event.contentDescription))
                .filterNotNull().joinToString(" | ")
            Diagnostic.noter(this, "$paquet $type classe=${event.className} «$textes»" +
                (event.source?.viewIdResourceName?.let { " #$it" } ?: ""))
        }
        val maintenant = SystemClock.elapsedRealtime()
        if (maintenant - derniereCapture < 1500) return
        derniereCapture = maintenant
        val racine = rootInActiveWindow ?: return
        if (racine.packageName?.toString() != paquet) return
        val arbre = Diagnostic.decrireArbre(racine)
        if (arbre == dernierArbre) return
        dernierArbre = arbre
        Diagnostic.noter(this, "Écran de $paquet :\n$arbre")
    }

    private fun signaler() {
        Stats.incrementer(this)
        Toast.makeText(this, R.string.toast_bloque, Toast.LENGTH_SHORT).show()
    }

    override fun onDestroy() {
        minuterie.removeCallbacks(ronde)
        minuterie.removeCallbacks(verifSite)
        rondeActive = false
        minuterie.removeCallbacks(synchroHeure)
        try { unregisterReceiver(recepteurApplis) } catch (_: Exception) {}
        try { unregisterReceiver(recepteurHeure) } catch (_: Exception) {}
        super.onDestroy()
    }

    override fun onInterrupt() {}

    private companion object {
        const val PERIODE_RONDE_MS = 500L
        const val DELAI_VERIF_SITE_MS = 400L
        const val DELAI_RECONTROLE_SITE_MS = 1500L
        const val RECIDIVE_SITE_MS = 2 * 60_000L
        const val PAGE_NEUTRE = "https://www.google.com/"
        const val PERIODE_SYNCHRO_OK_MS = 60 * 60_000L
        const val PERIODE_SYNCHRO_KO_MS = 5 * 60_000L
    }
}
