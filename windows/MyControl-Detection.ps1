# MyControl (Windows) - reconnaissance des navigateurs.
# Liste blanche : Google Chrome (signé par Google LLC) et Microsoft Edge (signé par Microsoft)
# sont autorisés, ainsi que tout ce que Microsoft signe (Copilot, WebView2, Teams, Outlook...).
# Tout autre navigateur - connu, inconnu ou portable - est considéré comme interdit.
# Cette liste est figée dans le script, comme NAVIGATEURS_AUTORISES sur Android.

# Noms d'exécutables de navigateurs connus (sans .exe, en minuscules).
$script:NavigateursConnus = @(
    'iexplore',
    'firefox', 'librewolf', 'waterfox', 'floorp', 'zen', 'palemoon', 'basilisk',
    'seamonkey', 'mullvadbrowser', 'tor', 'torbrowser', 'icecat',
    'brave', 'opera', 'opera_gx', 'operagx', 'vivaldi', 'chromium', 'thorium',
    'cromite', 'supermium', 'iron', 'slimjet', 'cent', 'centbrowser',
    'yandex', 'browser', 'whale', 'maxthon', 'ucbrowser', 'coccoc',
    'avastbrowser', 'avgbrowser', 'ccleanerbrowser', 'nortonbrowser', 'securebrowser',
    'epic', 'arc', 'comet', 'sidekick', 'wavebox', 'ghostbrowser', 'duckduckgo',
    'min', 'qutebrowser', 'falkon', 'midori', 'otter-browser', 'k-meleon',
    'lunascape', 'slimbrowser', 'polarity', 'safari', 'ladybird',
    '360chrome', '360se', 'qqbrowser', 'sogouexplorer', 'liebao',
    'blisk', 'naver', 'sputnik', 'aloha', 'kiwi',
    # Samsung Internet pour PC (renommé « Samsung Browser » en 2026), version Store ou installée.
    'samsunginternet', 'samsung internet', 'samsungbrowser', 'samsung browser',
    'samsunginternetuwpcomponent', 'sbrowser',
    # Navigateurs IA : vrais navigateurs avec navigation privée qu'on ne peut pas désactiver.
    'atlas', 'chatgpt atlas', 'chatgptatlas', 'dia', 'genspark', 'neon', 'fellou'
)

# Jamais bloqués, même s'ils ressemblent à un navigateur.
# WebView2 sert à Windows, Teams, Outlook... ; Thunderbird est un client mail.
$script:Exceptions = @('msedgewebview2', 'thunderbird', 'betterbird')

# Fichiers présents à côté de l'exécutable (ou dans un sous-dossier de version)
# qui trahissent un moteur de navigateur complet : Chromium, Edge, Opera, Gecko...
$script:FichiersMoteur = @('chrome.dll', 'msedge.dll', 'opera_browser.dll', 'browser.dll',
                           'vivaldi.dll', 'brave.dll', 'xul.dll')

# Marques et mots-clés lus dans les propriétés du fichier (description, produit, éditeur).
$script:RegexMarques = '(?i)(firefox|chromium|\bopera\b|\bbrave\b|vivaldi|librewolf|waterfox|floorp|' +
    'tor browser|mullvad browser|pale moon|yandex|maxthon|coc coc|cốc cốc|naver whale|thorium|' +
    'chatgpt atlas|samsung internet|samsung browser|mozilla corporation|brave software|opera norway|vivaldi technologies|' +
    'web browser|internet browser|navigateur web|navigateur internet|navegador)'
$script:RegexPasNavigateur = '(?i)(webview2|thunderbird|edge update|\bupdater?\b)'

# X (ex-Twitter) et Telegram : bloqués en entier, comme APPLIS_INTERDITES sur Android.
# Applis de bureau, versions Microsoft Store et clients alternatifs.
$script:AppsInterdites = @(
    'telegram', 'telegramdesktop', 'unigram', 'kotatogram', 'ayugram', '64gram', 'forkgram',
    'materialgram', 'exteragram', 'nekogram', 'nicegram', 'twitter', 'xcorp'
)
$script:RegexAppsInterdites = '(?i)(telegram|unigram|kotatogram|ayugram|\b64gram\b|twitter|\bX Corp)'

# Contournements : environnements isolés où un navigateur tournerait sans que MyControl le voie.
# - Windows Sandbox : un Windows jetable avec Edge, hors de portée des stratégies et de la surveillance ;
# - WSLg : la fenêtre des applis graphiques Linux (Firefox, Chromium installés dans WSL).
#   Le terminal WSL reste utilisable : seul l'affichage des applis graphiques Linux est coupé.
# Bloqués même s'ils sont signés par Microsoft.
$script:AppsContournement = @('windowssandbox', 'windowssandboxclient', 'windowssandboxremotesession',
                              'windowssandboxserver')
function Test-Contournement([string]$Chemin, [string]$Nom) {
    if ($script:AppsContournement -contains $Nom) { return $true }
    # msrdc.exe de WSLg (C:\Program Files\WSL\ ou ...\lxss\) ; le msrdc du Bureau à distance n'est pas touché.
    if ($Nom -eq 'msrdc' -and $Chemin -match '(?i)\\(WSL|lxss|wslg)\\') { return $true }
    return $false
}

# Applis d'IA : toujours autorisées (Claude, ChatGPT, Copilot, Perplexity, Gemini, Cursor,
# Ollama, LM Studio...), même si elles embarquent un moteur de navigateur (le navigateur intégré
# de ChatGPT, l'Edge intégré de Copilot), du moment qu'elles sont signées par leur éditeur.
# Seule exception : les "navigateurs IA" (Comet, ChatGPT Atlas...) restent bloqués, car ce sont
# de vrais navigateurs avec une navigation privée qu'on ne peut pas désactiver.
$script:AppsIA = @(
    'claude', 'chatgpt', 'codex', 'copilot', 'microsoft365copilot', 'm365copilot', 'perplexity',
    'cursor', 'windsurf', 'ollama', 'ollama app', 'lm studio', 'lmstudio', 'jan', 'gpt4all', 'msty',
    'mistral', 'lechat', 'gemini', 'deepseek', 'poe', 'grok', 'chatbox', 'anythingllm', 'notebooklm',
    'kiro', 'trae', 'zed', 'warp'
)
$script:RegexIA = '(?i)(anthropic|openai|perplexity|anysphere|codeium|ollama|element labs|lm studio|' +
    'mistral ai|deepseek|\bxai\b|chatgpt|\bclaude\b|\bcopilot\b|gemini|gpt4all|nomic|anythingllm)'

# Éditeurs de navigateurs (lus dans la signature numérique). Un logiciel signé par l'un d'eux
# n'a pas droit à l'exception « logiciel signé qui embarque un moteur ».
$script:RegexEditeursNavigateurs = '(?i)(brave software|opera norway|opera software|vivaldi|mozilla|' +
    'yandex|the browser company|perplexity|naver|coc coc|maxthon|avast|\bavg\b|gen digital|norton|' +
    'ccleaner|piriform|epic privacy|duckduckgo|ecosia|waterfox|ablaze|floorp|kagi|wavebox|sidekick|' +
    'ghost browser|tor project|mullvad|ucweb|qihoo|sogou|comodo|torch media|flashpeak|genspark|fellou)'

$script:CacheVerdicts = @{}

# Renvoie l'éditeur ("CN=..., O=...") si le fichier a une signature numérique valide, sinon $null.
function Get-Signataire([string]$Chemin) {
    try {
        $sig = Get-AuthenticodeSignature -FilePath $Chemin
        if ($sig.Status -eq 'Valid' -and $sig.SignerCertificate) { return $sig.SignerCertificate.Subject }
    } catch { }
    return $null
}

function Test-MoteurNavigateur([string]$Dossier) {
    foreach ($f in $script:FichiersMoteur) {
        if (Test-Path -LiteralPath (Join-Path $Dossier $f)) { return $true }
    }
    # Chrome, Brave, Vivaldi, Opera rangent leur moteur dans un sous-dossier "numéro de version".
    $sousDossiers = Get-ChildItem -LiteralPath $Dossier -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+(\.\d+)+$' } | Select-Object -First 5
    foreach ($d in $sousDossiers) {
        foreach ($f in $script:FichiersMoteur) {
            if (Test-Path -LiteralPath (Join-Path $d.FullName $f)) { return $true }
        }
    }
    return $false
}

# Renvoie $true si le programme est interdit (navigateur autre que Chrome ou Edge, X ou Telegram).
# Les applis d'IA et les logiciels signés qui embarquent un moteur de navigateur ne sont pas bloqués.
function Get-VerdictNavigateur([string]$Chemin, [string]$Nom) {
    $nom = $Nom.ToLowerInvariant()
    if ($script:AppsInterdites -contains $nom) { return $true }
    if (Test-Contournement $Chemin $nom) { return $true }
    if ($script:Exceptions -contains $nom) { return $false }

    $windir = $env:windir.TrimEnd('\') + '\'
    $dansWindows = $Chemin.StartsWith($windir, [StringComparison]::OrdinalIgnoreCase)

    $ressemble = $script:NavigateursConnus -contains $nom
    $parMoteur = $false   # reconnu seulement parce qu'il embarque un moteur de navigateur
    $info = $null
    if (-not $ressemble) {
        try { $info = (Get-Item -LiteralPath $Chemin -ErrorAction Stop).VersionInfo } catch { }
        $texte = if ($info) { "$($info.FileDescription) | $($info.ProductName) | $($info.CompanyName)" } else { '' }
        if ($texte -match $script:RegexAppsInterdites) { return $true }

        if ($texte -match $script:RegexMarques) { $ressemble = $true }
        # Appli d'IA : autorisée, sauf si elle embarque un moteur de navigateur sans être signée.
        elseif (($script:AppsIA -contains $nom) -or ($texte -match $script:RegexIA)) {
            if ($dansWindows -or -not (Test-MoteurNavigateur (Split-Path -Parent $Chemin))) { return $false }
            $ressemble = $true; $parMoteur = $true
        }
        elseif ($texte -match $script:RegexPasNavigateur) { return $false }
    }
    if (-not $ressemble -and -not $dansWindows) {
        $ressemble = Test-MoteurNavigateur (Split-Path -Parent $Chemin)
        $parMoteur = $ressemble
    }
    if (-not $ressemble) { return $false }

    $signataire = Get-Signataire $Chemin
    if ($signataire) {
        # Liste blanche : Chrome (Google) et Edge (Microsoft), avec leurs processus annexes.
        # Microsoft couvre aussi Copilot, WebView2, Teams, Outlook, Office... Internet Explorer
        # (retiré par Microsoft) reste bloqué : il a sa propre navigation InPrivate.
        if ($signataire -match 'O=Google LLC') { return $false }
        if ($signataire -match 'O=Microsoft Corporation' -and $nom -ne 'iexplore') { return $false }
        # Logiciel signé par son éditeur qui embarque un moteur de navigateur sans en être un
        # (ChatGPT, Steam, Spotify, jeux, logiciels pro...) : autorisé.
        if ($parMoteur -and $signataire -notmatch $script:RegexEditeursNavigateurs) { return $false }
    }
    return $true
}

function Test-NavigateurInterdit([string]$Chemin, [string]$Nom) {
    if ([string]::IsNullOrEmpty($Chemin)) { return $false }
    if ($script:CacheVerdicts.ContainsKey($Chemin)) { return $script:CacheVerdicts[$Chemin] }
    $v = [bool](Get-VerdictNavigateur $Chemin $Nom)
    $script:CacheVerdicts[$Chemin] = $v
    return $v
}

# Désinstallation d'Opera : son désinstalleur (opera.exe / launcher.exe / installer.exe lancé avec
# --uninstall) n'est pas fermé, pour pouvoir retirer Opera depuis Paramètres > Applications.
# Conditions, toutes obligatoires : programme signé par Opera, nom connu du désinstalleur, et
# argument --uninstall dans la ligne de commande. Le navigateur Opera lui-même reste bloqué.
$script:NomsDesinstalleurOpera = @('opera', 'opera_gx', 'launcher', 'installer')

function Test-DesinstallationOpera([string]$Chemin, [string]$Nom, [string]$LigneCommande) {
    if ([string]::IsNullOrEmpty($Chemin) -or [string]::IsNullOrEmpty($LigneCommande)) { return $false }
    if ($script:NomsDesinstalleurOpera -notcontains $Nom.ToLowerInvariant()) { return $false }
    if ($LigneCommande -notmatch '(?i)(^|\s)--uninstall(\s|=|$)') { return $false }
    $signataire = Get-Signataire $Chemin
    return [bool]($signataire -and $signataire -match 'O=Opera (Norway|Software)')
}

# Ligne de commande d'un processus (Get-Process ne la donne pas sous PowerShell 5.1).
function Get-LigneCommande([int]$Id) {
    try { return (Get-CimInstance Win32_Process -Filter "ProcessId=$Id" -ErrorAction Stop).CommandLine } catch { }
    return $null
}
