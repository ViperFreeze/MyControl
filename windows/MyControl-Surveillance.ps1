# MyControl (Windows) - surveillance.
# Lancé par la tâche planifiée \MyControl\MyControl (compte SYSTEM, au démarrage).
# Ferme tout navigateur autre que Chrome et Edge dès qu'il s'ouvre, et remet en place
# les stratégies des navigateurs si elles ont été retirées. Remet aussi l'horloge à l'heure si
# quelqu'un l'a changée à la main (le code de désactivation, lui, ne dépend pas de l'horloge).

$ErrorActionPreference = 'SilentlyContinue'
$Dossier = Join-Path $env:ProgramData 'MyControl'
$Journal = Join-Path $Dossier 'journal.log'

# Une seule instance à la fois (la tâche relance le script toutes les 5 min s'il s'est arrêté).
$creee = $false
$verrou = New-Object System.Threading.Mutex($true, 'Global\MyControlSurveillance', [ref]$creee)
if (-not $creee) { exit 0 }

. (Join-Path $Dossier 'MyControl-Detection.ps1')
. (Join-Path $Dossier 'MyControl-Strategies.ps1')
. (Join-Path $Dossier 'MyControl-Heure.ps1')

function Write-Journal([string]$Texte) {
    try {
        if ((Test-Path $Journal) -and (Get-Item $Journal).Length -gt 1MB) {
            Move-Item $Journal "$Journal.old" -Force
        }
        Add-Content -Path $Journal -Value ("{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $Texte) -Encoding UTF8
    } catch { }
}

Write-Journal 'Surveillance démarrée'
$prochaineVerifStrategies = [TimeSpan]::Zero
$DesinstallationVue = @{}
# Changement d'heure manuel : on compare l'horloge de Windows à un chronomètre interne
# (qu'on ne peut pas régler). Un saut, ou une vérification périodique, déclenche une
# comparaison avec l'heure d'Internet ; si l'écart dépasse 2 min, l'horloge est remise à l'heure.
$chrono = [Diagnostics.Stopwatch]::StartNew()
$repereHorloge = [datetime]::UtcNow
$repereChrono = $chrono.Elapsed
$prochaineVerifHeure = [TimeSpan]::FromSeconds(30)

while ($true) {
    foreach ($p in Get-Process) {
        if ($p.Id -le 4) { continue }
        $chemin = $p.Path
        if (-not $chemin) { continue }
        if (Test-NavigateurInterdit $chemin $p.ProcessName) {
            if (Test-DesinstallationOpera $chemin $p.ProcessName (Get-LigneCommande $p.Id)) {
                if (-not $DesinstallationVue.ContainsKey($p.Id)) {
                    $DesinstallationVue[$p.Id] = $true
                    Write-Journal "Autorisé (désinstallation d'Opera) : $($p.ProcessName)  ($chemin)"
                }
                continue
            }
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            Write-Journal "Bloqué : $($p.ProcessName)  ($chemin)"   # fermé sans message à l'écran
        }
    }

    $sautSecondes = (([datetime]::UtcNow - $repereHorloge) - ($chrono.Elapsed - $repereChrono)).TotalSeconds
    if ([Math]::Abs($sautSecondes) -gt 60 -or $chrono.Elapsed -ge $prochaineVerifHeure) {
        $ecart = Sync-HorlogeSiTrafiquee
        if ($null -ne $ecart -and [Math]::Abs($ecart) -gt $script:EcartMaxSecondes) {
            Write-Journal ("Horloge du PC décalée de {0:N0} min par rapport à Internet : remise à l'heure" -f ($ecart / 60))
        }
        # Sans Internet, on réessaie dans 2 min ; sinon toutes les 15 min.
        $delai = if ($null -eq $ecart) { 2 } else { 15 }
        $prochaineVerifHeure = $chrono.Elapsed + [TimeSpan]::FromMinutes($delai)
        $repereHorloge = [datetime]::UtcNow
        $repereChrono = $chrono.Elapsed
    }

    if ($chrono.Elapsed -ge $prochaineVerifStrategies) {
        $n = Set-MyControlStrategies
        if ($n -gt 0) { Write-Journal "Stratégies remises en place ($n valeur(s))" }
        $prochaineVerifStrategies = $chrono.Elapsed + [TimeSpan]::FromMinutes(1)
    }

    Start-Sleep -Milliseconds 1500
}
