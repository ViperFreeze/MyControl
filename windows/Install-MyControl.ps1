# MyControl (Windows) - installation.
# Seuls Google Chrome et Microsoft Edge restent utilisables (sans navigation privée) ;
# tous les autres navigateurs sont fermés dès qu'ils s'ouvrent.
# Relancer ce script met MyControl à jour (MyControl-MiseAJour.ps1 le fait aussi tout seul).

param([switch]$Silencieux)   # utilisé par la mise à jour automatique : aucune question

$ErrorActionPreference = 'Stop'

# --- Droits administrateur (relance automatique avec la fenêtre Oui/Non de Windows)
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    if ($Silencieux) { exit 1 }
    Start-Process powershell.exe -Verb RunAs -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    exit
}

$Source  = Split-Path -Parent $PSCommandPath
$Dossier = Join-Path $env:ProgramData 'MyControl'
$Fichiers = @('MyControl-Detection.ps1', 'MyControl-Strategies.ps1', 'MyControl-Surveillance.ps1',
              'MyControl-MiseAJour.ps1', 'Desactiver-MyControl.ps1',
              'Desactiver-MyControl.cmd', 'Mettre-a-jour-MyControl.cmd', 'version.txt')

function Write-Info([string]$Texte, [string]$Couleur = 'Gray') {
    if (-not $Silencieux) { Write-Host $Texte -ForegroundColor $Couleur }
}

if (-not $Silencieux) {
    Write-Host ''
    Write-Host '=== Installation de MyControl (Windows) ===' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Les autres navigateurs ouverts vont être fermés : enregistre ce qui doit l''être.' -ForegroundColor Yellow
    Read-Host 'Entrée pour continuer'
}

# --- Mise à jour : arrêter l'ancienne surveillance, sinon elle continuerait avec les anciennes règles
Stop-ScheduledTask -TaskName 'MyControl' -TaskPath '\MyControl\' -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*MyControl-Surveillance.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }

# --- 1. Copie des scripts dans C:\ProgramData\MyControl (modifiable par un administrateur uniquement)
if (-not (Test-Path $Dossier)) { New-Item -ItemType Directory -Path $Dossier | Out-Null }
foreach ($f in $Fichiers) {
    $de = Join-Path $Source $f
    if (Test-Path -LiteralPath $de) { Copy-Item -LiteralPath $de -Destination (Join-Path $Dossier $f) -Force }
    elseif ($f -like '*.ps1') { throw "Fichier manquant : $f" }
}
# SID universels : Administrateurs (S-1-5-32-544), SYSTEM (S-1-5-18), Utilisateurs (S-1-5-32-545)
& icacls.exe $Dossier /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
Write-Info "[1/4] Fichiers installés dans $Dossier" 'Green'

# --- 2. Stratégies des navigateurs
. (Join-Path $Dossier 'MyControl-Strategies.ps1')
Set-MyControlStrategies | Out-Null
Write-Info '[2/4] Stratégies appliquées : Chrome, Edge et ChatGPT sans navigation privée ni mode Invité ;' 'Green'
Write-Info '      Brave, Chromium et Firefox sans navigation privée et sans aucun site.' 'Green'

# --- 3. Tâche planifiée de surveillance (compte SYSTEM)
$script = Join-Path $Dossier 'MyControl-Surveillance.ps1'
$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`""
$declencheurs = @(
    (New-ScheduledTaskTrigger -AtStartup),
    (New-ScheduledTaskTrigger -AtLogOn),
    # Relance toutes les 5 min si la surveillance s'est arrêtée (une seule instance tourne à la fois)
    (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5))
)
$reglages = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
$compte = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest

Register-ScheduledTask -TaskName 'MyControl' -TaskPath '\MyControl\' -Action $action `
    -Trigger $declencheurs -Settings $reglages -Principal $compte `
    -Description 'MyControl : seuls Google Chrome et Microsoft Edge sont autorisés, sans navigation privée.' -Force | Out-Null
Start-ScheduledTask -TaskName 'MyControl' -TaskPath '\MyControl\'
Write-Info '[3/4] Surveillance démarrée (tâche planifiée \MyControl\MyControl).' 'Green'

# --- 4. Mise à jour automatique (compte SYSTEM) : au démarrage, puis toutes les 3 heures.
# Lors d'une mise à jour automatique, cette tâche est justement en train de tourner : on ne la
# réenregistre pas (ça pourrait l'interrompre au milieu), elle existe déjà.
$tacheMaj = Get-ScheduledTask -TaskName 'MiseAJour' -TaskPath '\MyControl\' -ErrorAction SilentlyContinue
if (-not ($Silencieux -and $tacheMaj)) {
    $scriptMaj = Join-Path $Dossier 'MyControl-MiseAJour.ps1'
    $actionMaj = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$scriptMaj`" -Auto"
    $demarrage = New-ScheduledTaskTrigger -AtStartup
    $demarrage.Delay = 'PT3M'   # laisser le temps à la connexion Internet d'arriver
    $declencheursMaj = @(
        $demarrage,
        (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(10) -RepetitionInterval (New-TimeSpan -Hours 3))
    )
    $reglagesMaj = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -RunOnlyIfNetworkAvailable -MultipleInstances IgnoreNew `
        -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
    Register-ScheduledTask -TaskName 'MiseAJour' -TaskPath '\MyControl\' -Action $actionMaj `
        -Trigger $declencheursMaj -Settings $reglagesMaj -Principal $compte `
        -Description 'MyControl : installe automatiquement la dernière version publiée sur GitHub.' -Force | Out-Null
}
Write-Info '[4/4] Mise à jour automatique activée (au démarrage, puis toutes les 3 heures).' 'Green'

# --- Raccourcis dans le menu Démarrer (pour tous les comptes)
try {
    $menu = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\MyControl'
    if (-not (Test-Path $menu)) { New-Item -ItemType Directory -Path $menu | Out-Null }
    $shell = New-Object -ComObject WScript.Shell
    foreach ($r in @(@('Mettre à jour MyControl', 'Mettre-a-jour-MyControl.cmd'),
                     @('Désactiver MyControl', 'Desactiver-MyControl.cmd'))) {
        $lnk = $shell.CreateShortcut((Join-Path $menu "$($r[0]).lnk"))
        $lnk.TargetPath = Join-Path $Dossier $r[1]
        $lnk.WorkingDirectory = $Dossier
        $lnk.Save()
    }
} catch { }

if (-not $Silencieux) {
    Write-Host ''
    Write-Host 'Terminé.' -ForegroundColor Cyan
    Write-Host 'Pour vérifier : ouvre chrome://policy dans Chrome (IncognitoModeAvailability = 1)'
    Write-Host '                et edge://policy dans Edge (InPrivateModeAvailability = 1).'
    Write-Host 'Mises à jour : automatiques, ou menu Démarrer > MyControl > « Mettre à jour MyControl ».'
    Write-Host 'Journal : ' (Join-Path $Dossier 'journal.log')
    Write-Host ''
    Read-Host 'Entrée pour fermer'
}
