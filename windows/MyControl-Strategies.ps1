# MyControl (Windows) - stratégies officielles des navigateurs.
# Chrome, Edge et le navigateur intégré de ChatGPT : navigation privée et mode Invité désactivés,
# X, Telegram, Tube8 et ToonFR bloqués. Les notifications des sites restent autorisées.
# Autres navigateurs : navigation privée désactivée ET toutes les adresses bloquées,
# pour qu'ils restent inutilisables même s'ils arrivaient à s'ouvrir.

$script:StrategiesValeurs = @(
    # Google Chrome (autorisé)
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Google\Chrome'; Nom = 'IncognitoModeAvailability'; Valeur = 1 }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Google\Chrome'; Nom = 'BrowserGuestModeEnabled';   Valeur = 0 }
    # Microsoft Edge (autorisé ; vaut aussi pour l'Edge intégré à Copilot)
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Nom = 'InPrivateModeAvailability'; Valeur = 1 }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Nom = 'BrowserGuestModeEnabled';   Valeur = 0 }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Nom = 'StartupBoostEnabled';       Valeur = 0 }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Nom = 'BackgroundModeEnabled';     Valeur = 0 }
    # ChatGPT (appli de bureau) : son navigateur intégré lit les stratégies Chromium à cet endroit
    @{ Cle = 'HKLM:\SOFTWARE\Policies\OpenAI\Codex'; Nom = 'IncognitoModeAvailability'; Valeur = 1 }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\OpenAI\Codex'; Nom = 'BrowserGuestModeEnabled';   Valeur = 0 }
    # Brave
    @{ Cle = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'; Nom = 'IncognitoModeAvailability'; Valeur = 1 }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave'; Nom = 'TorDisabled';               Valeur = 1 }
    # Chromium
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Chromium'; Nom = 'IncognitoModeAvailability'; Valeur = 1 }
    # Firefox
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox'; Nom = 'DisablePrivateBrowsing'; Valeur = 1 }
)

# Listes d'adresses bloquées (valeurs "1", "2"... de la clé).
# Chrome, Edge, ChatGPT : uniquement X (ex-Twitter), Telegram, Tube8 et ToonFR, sous-domaines compris.
# Autres navigateurs : toutes les adresses.
$script:SitesInterdits = @('x.com', 'twitter.com', 't.co', 'twimg.com', 'telegram.org', 'telegram.me', 't.me',
    'tube8.com', 'tube8.fr', 'tube8.es', 'tube8.net', 'toonfr.com', 'toonfr.fr', 'toonfr.net', 'toonfr.org')
$script:StrategiesListes = @(
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Google\Chrome\URLBlocklist';             Valeurs = $script:SitesInterdits }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\URLBlocklist';            Valeurs = $script:SitesInterdits }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\OpenAI\Codex\URLBlocklist';              Valeurs = $script:SitesInterdits }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\BraveSoftware\Brave\URLBlocklist';       Valeurs = @('*') }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Chromium\URLBlocklist';                  Valeurs = @('*') }
    @{ Cle = 'HKLM:\SOFTWARE\Policies\Mozilla\Firefox\WebsiteFilter\Block';    Valeurs = @('<all_urls>') }
)

$script:ClesNotificationsARetirer = @('HKLM:\SOFTWARE\Policies\Google\Chrome',
    'HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'HKLM:\SOFTWARE\Policies\OpenAI\Codex')

function Initialize-Cle([string]$Cle) {
    # Attention : New-Item -Force sur une clé existante l'effacerait, d'où le test.
    if (-not (Test-Path -LiteralPath $Cle)) { New-Item -Path $Cle -Force | Out-Null }
}

# Applique les stratégies. N'écrit que ce qui manque ou a été modifié.
# Renvoie le nombre de valeurs (ré)écrites.
function Set-MyControlStrategies {
    $ecrites = 0
    # Une version publiée le 17/12/2026 interdisait les notifications des sites par erreur :
    # on retire ce réglage s'il a été écrit, pour que Chrome, Edge et ChatGPT les retrouvent.
    foreach ($c in $script:ClesNotificationsARetirer) {
        if ((Get-ItemProperty -LiteralPath $c -Name 'DefaultNotificationsSetting' -ErrorAction SilentlyContinue).DefaultNotificationsSetting -eq 2) {
            Remove-ItemProperty -LiteralPath $c -Name 'DefaultNotificationsSetting' -ErrorAction SilentlyContinue
        }
    }
    foreach ($s in $script:StrategiesValeurs) {
        Initialize-Cle $s.Cle
        $actuelle = (Get-ItemProperty -LiteralPath $s.Cle -Name $s.Nom -ErrorAction SilentlyContinue).($s.Nom)
        if ($actuelle -ne $s.Valeur) {
            New-ItemProperty -LiteralPath $s.Cle -Name $s.Nom -Value $s.Valeur -PropertyType DWord -Force | Out-Null
            $ecrites++
        }
    }
    foreach ($l in $script:StrategiesListes) {
        Initialize-Cle $l.Cle
        for ($i = 0; $i -lt $l.Valeurs.Count; $i++) {
            $n = [string]($i + 1)
            $actuelle = (Get-ItemProperty -LiteralPath $l.Cle -Name $n -ErrorAction SilentlyContinue).$n
            if ($actuelle -ne $l.Valeurs[$i]) {
                New-ItemProperty -LiteralPath $l.Cle -Name $n -Value $l.Valeurs[$i] -PropertyType String -Force | Out-Null
                $ecrites++
            }
        }
    }
    return $ecrites
}

# Retire uniquement ce que MyControl a écrit.
function Remove-MyControlStrategies {
    foreach ($s in $script:StrategiesValeurs) {
        Remove-ItemProperty -LiteralPath $s.Cle -Name $s.Nom -ErrorAction SilentlyContinue
    }
    foreach ($l in $script:StrategiesListes) {
        for ($i = 0; $i -lt $l.Valeurs.Count; $i++) {
            $n = [string]($i + 1)
            $actuelle = (Get-ItemProperty -LiteralPath $l.Cle -Name $n -ErrorAction SilentlyContinue).$n
            if ($actuelle -eq $l.Valeurs[$i]) {
                Remove-ItemProperty -LiteralPath $l.Cle -Name $n -ErrorAction SilentlyContinue
            }
        }
    }
}
