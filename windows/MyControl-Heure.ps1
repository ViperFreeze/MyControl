# MyControl (Windows) - heure fiable.
# Le code de désactivation n'est donné qu'entre 4h et 5h du matin. Pour qu'avancer l'horloge
# du PC (ou changer de fuseau horaire) ne serve à rien, l'heure n'est JAMAIS lue sur l'horloge
# de Windows : elle vient d'Internet (en-tête « Date » de grands sites en HTTPS, impossible à
# falsifier sans casser le chiffrement), puis elle est convertie en heure de Paris avec un
# fuseau figé ici, quel que soit le fuseau choisi dans Windows.
# Sans Internet, l'heure n'est pas vérifiable : le code n'est alors pas donné.

$script:SourcesHeure = @(
    'https://www.google.com/generate_204',
    'https://www.microsoft.com/',
    'https://www.cloudflare.com/',
    'https://github.com/'
)
$script:FuseauParis = 'Romance Standard Time'   # Paris (heure d'hiver / d'été gérée par Windows)
$script:EcartMaxSecondes = 120               # au-delà : l'horloge du PC a été trafiquée

# Heure UTC lue dans l'en-tête Date d'une réponse HTTPS, ou $null.
function Get-HeureDepuisSite([string]$Url) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $req = [Net.HttpWebRequest]::Create($Url)
        $req.Method = 'HEAD'
        $req.Timeout = 5000
        $req.AllowAutoRedirect = $false
        $req.UserAgent = 'MyControl'
        try { $rep = $req.GetResponse() } catch [Net.WebException] { $rep = $_.Exception.Response }
        if (-not $rep) { return $null }
        $date = $rep.Headers['Date']
        $rep.Close()
        if (-not $date) { return $null }
        return [DateTimeOffset]::Parse($date, [Globalization.CultureInfo]::InvariantCulture).UtcDateTime
    } catch { return $null }
}

# Heure UTC fiable (Internet), ou $null si aucune source ne répond.
# Deux sources qui concordent (à 2 min près) sont préférées ; à défaut, une seule suffit
# (en HTTPS, une réponse ne peut pas être inventée par un programme local sans droits admin).
function Get-HeureUtcFiable {
    $vues = @()
    foreach ($u in $script:SourcesHeure) {
        $t = Get-HeureDepuisSite $u
        if ($null -eq $t) { continue }
        foreach ($v in $vues) {
            if ([Math]::Abs(($t - $v).TotalSeconds) -le $script:EcartMaxSecondes) { return $t }
        }
        $vues += $t
    }
    if ($vues.Count -gt 0) { return $vues[0] }
    return $null
}

function ConvertTo-HeureParis([datetime]$Utc) {
    $u = [datetime]::SpecifyKind($Utc, [DateTimeKind]::Utc)
    return [TimeZoneInfo]::ConvertTimeFromUtc($u, [TimeZoneInfo]::FindSystemTimeZoneById($script:FuseauParis))
}

# Heure de Paris fiable, ou $null sans Internet.
function Get-HeureParisFiable {
    $u = Get-HeureUtcFiable
    if ($null -eq $u) { return $null }
    return ConvertTo-HeureParis $u
}

# Remet l'horloge de Windows à l'heure (service de temps actif + réglage « heure automatique »).
function Repair-HorlogeWindows {
    try {
        $cle = 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters'
        if ((Get-ItemProperty $cle -ErrorAction SilentlyContinue).Type -ne 'NTP') {
            Set-ItemProperty $cle -Name 'Type' -Value 'NTP'
        }
        Set-Service -Name W32Time -StartupType Automatic -ErrorAction SilentlyContinue
        Start-Service -Name W32Time -ErrorAction SilentlyContinue
        & w32tm.exe /config /update | Out-Null
        & w32tm.exe /resync /force | Out-Null
    } catch { }
}

# Si l'horloge du PC s'écarte de plus de 2 min de l'heure d'Internet, la remet d'aplomb
# directement à partir de l'heure d'Internet. Renvoie l'écart constaté (secondes) ou $null.
function Sync-HorlogeSiTrafiquee {
    $u = Get-HeureUtcFiable
    if ($null -eq $u) { return $null }
    $ecart = ([datetime]::UtcNow - $u).TotalSeconds
    if ([Math]::Abs($ecart) -gt $script:EcartMaxSecondes) {
        Repair-HorlogeWindows
        # Si le service de temps n'a pas suffi (pare-feu, NTP bloqué...), on règle l'heure nous-mêmes.
        $u2 = Get-HeureUtcFiable
        if ($null -ne $u2 -and [Math]::Abs(([datetime]::UtcNow - $u2).TotalSeconds) -gt $script:EcartMaxSecondes) {
            try { Set-Date -Date $u2.ToLocalTime() | Out-Null } catch { }
        }
    }
    return $ecart
}
