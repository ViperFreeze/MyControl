# MyControl (Windows) - mise à jour.
# Télécharge la dernière version publiée sur GitHub et l'installe à la place de l'ancienne,
# sans code de désactivation et sans rien supprimer à la main.
# - Automatique : la tâche planifiée \MyControl\MiseAJour lance ce script (-Auto) tous les jours
#   à 4 h du matin, et seulement à ce moment-là.
# - Manuelle : menu Démarrer > MyControl > « Mettre à jour MyControl ».
# Une mise à jour ne peut venir que de la Release officielle du dépôt ViperFreeze/MyControl :
# elle ne permet donc pas de désactiver MyControl.

param(
    [switch]$Auto,        # lancé par la tâche planifiée : aucune fenêtre, aucune question
    [string]$Zip = ''     # zip local à utiliser à la place du téléchargement (tests)
)

$ErrorActionPreference = 'Stop'
$Url     = 'https://github.com/ViperFreeze/MyControl/releases/download/windows/MyControl-Windows.zip'
$Dossier = Join-Path $env:ProgramData 'MyControl'
$Journal = Join-Path $Dossier 'journal.log'
# Dossier de travail dans ProgramData\MyControl (modifiable par un administrateur uniquement) :
# un compte standard ne peut pas glisser ses propres fichiers dans la mise à jour.
$Travail = Join-Path $Dossier 'maj'
$Fichiers = @('Install-MyControl.ps1', 'MyControl-Detection.ps1', 'MyControl-Heure.ps1', 'MyControl-Strategies.ps1',
              'MyControl-Surveillance.ps1', 'MyControl-MiseAJour.ps1', 'Desactiver-MyControl.ps1')

function Write-Etat([string]$Texte, [string]$Couleur = 'Gray') {
    if (-not $Auto) { Write-Host $Texte -ForegroundColor $Couleur }
    try { Add-Content -Path $Journal -Value ("{0:yyyy-MM-dd HH:mm:ss}  Mise à jour : {1}" -f (Get-Date), $Texte) -Encoding UTF8 } catch { }
}
function Exit-Fin([int]$Code) {
    if (-not $Auto) { Write-Host ''; Read-Host 'Entrée pour fermer' | Out-Null }
    exit $Code
}

# --- Droits administrateur (lancement manuel : fenêtre Oui/Non de Windows)
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    if ($Auto) { exit 1 }
    Start-Process powershell.exe -Verb RunAs -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    exit
}

# --- Une seule mise à jour à la fois
$creee = $false
$verrou = New-Object System.Threading.Mutex($true, 'Global\MyControlMiseAJour', [ref]$creee)
if (-not $creee) { Write-Etat 'une mise à jour est déjà en cours.'; Exit-Fin 0 }

if (-not $Auto) {
    Write-Host ''
    Write-Host '=== Mise à jour de MyControl ===' -ForegroundColor Cyan
    Write-Host ''
}

try {
    if (Test-Path $Travail) { Remove-Item $Travail -Recurse -Force }
    New-Item -ItemType Directory -Path $Travail | Out-Null
    $archive = Join-Path $Travail 'MyControl-Windows.zip'

    # --- 1. Téléchargement
    if ($Zip) {
        Copy-Item -LiteralPath $Zip -Destination $archive
    } else {
        if (-not $Auto) { Write-Host 'Téléchargement de la dernière version...' }
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $Url -OutFile $archive -UseBasicParsing -TimeoutSec 60
    }
    Expand-Archive -LiteralPath $archive -DestinationPath $Travail -Force
    $source = Join-Path $Travail 'MyControl-Windows'
    if (-not (Test-Path $source)) { $source = $Travail }

    # --- 2. Déjà à jour ?
    $nouvelle = ''
    $fichierVersion = Join-Path $source 'version.txt'
    if (Test-Path $fichierVersion) { $nouvelle = (Get-Content $fichierVersion -Raw).Trim() }
    $actuelle = ''
    $versionInstallee = Join-Path $Dossier 'version.txt'
    if (Test-Path $versionInstallee) { $actuelle = (Get-Content $versionInstallee -Raw).Trim() }
    if ($nouvelle -and $nouvelle -eq $actuelle) {
        if (-not $Auto) { Write-Host "MyControl est déjà à jour (version $($actuelle.Substring(0, [Math]::Min(7, $actuelle.Length))))." -ForegroundColor Green }
        Remove-Item $Travail -Recurse -Force -ErrorAction SilentlyContinue
        Exit-Fin 0
    }

    # --- 3. Vérification avant d'installer : tous les fichiers présents, aucune erreur de syntaxe.
    # Une version abîmée n'est jamais installée : l'ancienne reste en place.
    foreach ($f in $Fichiers) {
        $chemin = Join-Path $source $f
        if (-not (Test-Path -LiteralPath $chemin)) { throw "fichier manquant dans la nouvelle version : $f" }
        $erreurs = $null
        [System.Management.Automation.Language.Parser]::ParseFile($chemin, [ref]$null, [ref]$erreurs) | Out-Null
        if ($erreurs) { throw "erreur de syntaxe dans $f : $($erreurs[0].Message)" }
    }

    # --- 4. Installation (le nouvel installeur arrête l'ancienne surveillance et la remplace)
    if (-not $Auto) { Write-Host 'Installation de la nouvelle version...' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $source 'Install-MyControl.ps1') -Silencieux
    if ($LASTEXITCODE -ne 0) { throw "l'installation a échoué (code $LASTEXITCODE)" }

    $court = if ($nouvelle) { $nouvelle.Substring(0, [Math]::Min(7, $nouvelle.Length)) } else { '?' }
    Write-Etat "MyControl mis à jour (version $court)." 'Green'
    Remove-Item $Travail -Recurse -Force -ErrorAction SilentlyContinue
    Exit-Fin 0
}
catch {
    Write-Etat "échec, l'ancienne version reste active ($($_.Exception.Message))" 'Yellow'
    Remove-Item $Travail -Recurse -Force -ErrorAction SilentlyContinue
    Exit-Fin 1
}
