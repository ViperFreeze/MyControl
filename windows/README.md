# MyControl pour Windows

Sur le PC, **seuls Google Chrome et Microsoft Edge sont autorisés**, et sans navigation privée
(InPrivate) ni mode Invité. Tous les autres navigateurs (Firefox, Brave, Opera / Opera GX, Vivaldi, Tor, navigateurs
portables ou installés plus tard…) sont **fermés dès qu'ils s'ouvrent**.

**Les applis d'IA restent toujours utilisables** : Claude, ChatGPT, Codex, Copilot, Perplexity,
Gemini, Mistral Le Chat, DeepSeek, Cursor, Windsurf, Ollama, LM Studio… ne sont jamais fermées,
et leurs sites (claude.ai, chatgpt.com, copilot.microsoft.com…) marchent dans Chrome et Edge.
L'appli **ChatGPT** garde son navigateur intégré (sans navigation privée), et l'appli **Copilot**
son Edge intégré. Seuls les **navigateurs IA** (Perplexity Comet, ChatGPT Atlas…) restent
bloqués : ce sont de vrais navigateurs, avec une navigation privée qu'on ne peut pas désactiver.

**Les logiciels du PC fonctionnent normalement** : tout ce qui est signé par Microsoft (Copilot,
WebView2, Teams, Outlook, Office…) et les logiciels signés par leur éditeur qui embarquent un
moteur de navigateur sans en être un (Steam, Spotify, jeux, logiciels pro…) ne sont pas fermés.

**X (ex-Twitter) et Telegram sont bloqués en entier**, comme sur Android :
- les applis de bureau (Telegram Desktop, Unigram, Kotatogram, AyuGram, 64Gram… et l'appli X) sont
  fermées dès qu'elles s'ouvrent ;
- dans Chrome, Edge et l'appli ChatGPT, les sites `x.com`, `twitter.com`, `t.co`, `twimg.com`, `telegram.org` (donc
  Telegram Web), `t.me` et `telegram.me` sont bloqués, sous-domaines compris. Les tweets intégrés
  dans d'autres sites ne s'affichent donc plus non plus.

**Les sites Tube8 et ToonFR sont bloqués** dans Chrome, Edge et l'appli ChatGPT, sous-domaines compris.

**Les sites pornographiques sont bloqués** dans Chrome, Edge et l'appli ChatGPT, par trois moyens :
- les plus connus et les extensions `.xxx`, `.porn`, `.sex`, `.adult` sont dans la liste d'adresses bloquées ;
- ces navigateurs passent par le DNS familial de Cloudflare (`family.cloudflare-dns.com`), qui refuse les
  sites pour adultes et les sites malveillants. S'il est injoignable, ou dans les toutes
  premières secondes après l'ouverture du navigateur, le DNS habituel prend le relais ;
- Chrome utilise en plus le filtre SafeSites de Google.

## Télécharger

Lien direct : <https://github.com/ViperFreeze/MyControl/releases/download/windows/MyControl-Windows.zip>
(reconstruit automatiquement à chaque modification du dossier `windows/`).

## Installer

1. Décompresse le zip, puis **double-clic sur `Installer-MyControl.cmd`** → Windows demande
   l'autorisation administrateur → **Oui**.
2. Enregistre ce qui est ouvert dans d'autres navigateurs (Firefox, Brave…) : ils vont être fermés.

Vérification : `chrome://policy` dans Chrome → `IncognitoModeAvailability` doit valoir `1` ;
`edge://policy` dans Edge → `InPrivateModeAvailability` doit valoir `1`.

## Comment ça marche

Deux protections qui se complètent :

1. **Surveillance** (tâche planifiée `\MyControl\MyControl`, compte SYSTEM, lancée au démarrage) :
   toutes les 1,5 s, tout navigateur autre que Chrome et Edge est fermé. Un navigateur est reconnu :
   - par son nom (plus de 70 navigateurs connus) ;
   - par son **moteur** : un programme qui embarque Chromium, Edge, Opera ou Gecko (Firefox) est un
     navigateur, même inconnu, renommé ou portable ;
   - par ses propriétés (description, produit, éditeur : Mozilla, Brave, Opera, Vivaldi…).

   Chrome et Edge sont reconnus par leur **signature numérique** (Google, Microsoft) : une copie
   de Chromium appelée `chrome.exe` ou `msedge.exe` reste bloquée. Internet Explorer et Samsung
   Internet (« Samsung Browser ») restent bloqués.
   Ne sont jamais bloqués : tout ce que Microsoft signe (Copilot, WebView2, Teams, Outlook…),
   Thunderbird, les programmes de Windows, les applis d'IA, et les logiciels signés par leur
   éditeur qui embarquent un moteur de navigateur (sauf si l'éditeur fait des navigateurs :
   Brave, Opera, Mozilla, Perplexity…). Un Chromium portable non signé reste bloqué.

   **Désinstaller Opera reste possible** (Paramètres → Applications → Opera → Désinstaller) :
   le désinstalleur d'Opera n'est pas fermé, à condition d'être signé par Opera et lancé avec
   `--uninstall`. Le navigateur Opera lui-même reste bloqué.

   Si les stratégies ci-dessous sont retirées, la surveillance les remet en place dans la minute.
   Les blocages sont notés dans `C:\ProgramData\MyControl\journal.log`. Le programme est
   fermé sans aucun message à l'écran.

2. **Stratégies officielles des navigateurs** (celles du contrôle parental et des entreprises) :
   - Chrome, Edge (et l'Edge intégré à Copilot), navigateur intégré de ChatGPT : navigation
     privée et mode Invité désactivés, X et Telegram bloqués (les notifications des sites
     restent autorisées) ;
   - Brave, Chromium, Firefox : navigation privée désactivée **et tous les sites bloqués**,
     pour qu'ils restent inutilisables même s'ils arrivaient à s'ouvrir une seconde.

## Mettre à jour

**Rien à faire :** MyControl vérifie tout seul s'il existe une nouvelle version **tous les jours
à 4 h du matin, et seulement à ce moment-là**, puis l'installe à la place de l'ancienne. Si le PC
est éteint ou sans Internet à 4 h, la mise à jour attend le lendemain. Pas de code, rien à supprimer.

Pour mettre à jour tout de suite : menu Démarrer → **MyControl** → **Mettre à jour MyControl**
(ou `C:\ProgramData\MyControl\Mettre-a-jour-MyControl.cmd`) → **Oui**.

La mise à jour ne vient que de la Release officielle du dépôt (le lien de téléchargement
ci-dessus) : elle ne peut pas servir à désactiver MyControl. Avant d'installer, elle vérifie que
tous les fichiers sont là et sans erreur ; sinon l'ancienne version reste en place. Chaque mise à
jour est notée dans `C:\ProgramData\MyControl\journal.log`.

## Désactiver

Menu Démarrer → MyControl → **Désactiver MyControl** (ou `Desactiver-MyControl.cmd`) :
**demande → le code à 6 chiffres n'est donné qu'entre 4h et 5h du matin** (et au moins 10 minutes
après la demande) → on le recopie avant 5h00 → tout est retiré. Passé 5h, il faut attendre le
lendemain. Le script indique à quelle heure revenir ; une demande reste valable 32 heures.

**Changer l'heure du PC ne sert à rien** : l'heure n'est jamais lue sur l'horloge de Windows.
Elle vient d'Internet (en-tête « Date » de grands sites en HTTPS) et est convertie en heure de
Paris, quel que soit le fuseau choisi dans Windows. Sans Internet, le code n'est pas donné.
En plus, la surveillance compare l'horloge de Windows à l'heure d'Internet (tout de suite après
un changement d'heure, puis toutes les 15 min) et la **remet à l'heure** si elle est décalée de
plus de 2 minutes (réglage « heure automatique » réactivé, synchronisation forcée).

**Autres contournements fermés** : Windows Sandbox (un Windows jetable où Edge tournerait sans
restrictions) est fermé dès qu'il s'ouvre, ainsi que l'affichage des applis graphiques Linux de
WSL (WSLg : un Firefox installé dans WSL). Le terminal WSL reste utilisable.

## Limite importante

La protection résiste bien à l'impulsion, mais **pas à un compte administrateur** : un admin peut
supprimer la tâche planifiée à la main. Le vrai verrou : utilise au quotidien un **compte Windows
standard**, installe MyControl depuis un compte administrateur, et garde son mot de passe à part
(ou confie-le à quelqu'un). Un compte standard ne peut ni arrêter la surveillance, ni retirer les
stratégies, ni lancer la désactivation.

## Mise à jour depuis l'ancienne version Windows

Lance une dernière fois `Installer-MyControl.cmd` à la main : il arrête l'ancienne surveillance,
la remplace et active la mise à jour automatique. Ensuite, plus besoin.
