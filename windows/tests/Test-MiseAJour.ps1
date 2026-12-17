# Test de la mise à jour, sur un vrai Windows (GitHub Actions) : installation silencieuse,
# mise à jour vers une nouvelle version, « déjà à jour », refus d'une version abîmée.
$ErrorActionPreference = 'Stop'
$racine  = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$Dossier = Join-Path $env:ProgramData 'MyControl'
$tmp     = Join-Path $env:RUNNER_TEMP 'maj-test'
$echecs  = 0
function Verifier([bool]$Condition, [string]$Texte) {
    Write-Host ("{0}  {1}" -f $(if ($Condition) { 'OK  ' } else { 'ECHEC' }), $Texte)
    if (-not $Condition) { $script:echecs++ }
}
function Version-Installee { (Get-Content (Join-Path $Dossier 'version.txt') -Raw).Trim() }

# Prépare un paquet comme celui de la Release, avec la version donnée.
function New-Paquet([string]$Version, [switch]$Abime) {
    $d = Join-Path $tmp $Version
    $p = Join-Path $d 'MyControl-Windows'
    New-Item -ItemType Directory -Force $p | Out-Null
    Copy-Item "$racine\*.ps1", "$racine\*.cmd", "$racine\README.md" $p
    Set-Content (Join-Path $p 'version.txt') $Version
    if ($Abime) { Add-Content (Join-Path $p 'MyControl-Detection.ps1') 'function {' }
    $zip = Join-Path $tmp "$Version.zip"
    Compress-Archive $p $zip -Force
    return @{ Dossier = $p; Zip = $zip }
}

$v1 = New-Paquet 'v1'
$v2 = New-Paquet 'v2'
$casse = New-Paquet 'v3-abimee' -Abime

# 1. Installation silencieuse de v1
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $v1.Dossier 'Install-MyControl.ps1') -Silencieux
Verifier ($LASTEXITCODE -eq 0) 'installation silencieuse'
Verifier ((Version-Installee) -eq 'v1') 'version v1 installée'
Verifier ([bool](Get-ScheduledTask -TaskName 'MyControl' -TaskPath '\MyControl\' -ErrorAction SilentlyContinue)) 'tâche de surveillance'
Verifier ([bool](Get-ScheduledTask -TaskName 'MiseAJour' -TaskPath '\MyControl\' -ErrorAction SilentlyContinue)) 'tâche de mise à jour'
Verifier (Test-Path (Join-Path $Dossier 'Mettre-a-jour-MyControl.cmd')) 'Mettre-a-jour-MyControl.cmd copié'
Verifier (Test-Path (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\MyControl\Mettre à jour MyControl.lnk')) 'raccourci menu Démarrer'

# 2. Mise à jour v1 -> v2
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Dossier 'MyControl-MiseAJour.ps1') -Auto -Zip $v2.Zip
Verifier ($LASTEXITCODE -eq 0) 'mise à jour vers v2'
Verifier ((Version-Installee) -eq 'v2') 'version v2 installée'
$tm = Get-ScheduledTask -TaskName 'MiseAJour' -TaskPath '\MyControl\' -ErrorAction SilentlyContinue
$dt = @($tm.Triggers)
Verifier (($dt.Count -eq 1) -and ($dt[0].CimClass.CimClassName -eq 'MSFT_TaskDailyTrigger') -and (([datetime]$dt[0].StartBoundary).ToString('HH:mm') -eq '04:00')) 'mise à jour seulement à 4 h'
Start-Sleep -Seconds 3
$surv = @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
    Where-Object { $_.CommandLine -like '*MyControl-Surveillance.ps1*' })
Verifier ($surv.Count -eq 1) "une seule surveillance en cours après la mise à jour ($($surv.Count))"

# 3. Déjà à jour
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Dossier 'MyControl-MiseAJour.ps1') -Auto -Zip $v2.Zip
Verifier ($LASTEXITCODE -eq 0) 'déjà à jour : rien à faire'

# 4. Version abîmée : refusée, v2 reste en place
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Dossier 'MyControl-MiseAJour.ps1') -Auto -Zip $casse.Zip
Verifier ($LASTEXITCODE -ne 0) 'version abîmée refusée'
Verifier ((Version-Installee) -eq 'v2') 'v2 toujours installée'
Verifier (-not (Test-Path (Join-Path $Dossier 'maj'))) 'dossier de travail nettoyé'

Get-Content (Join-Path $Dossier 'journal.log') -ErrorAction SilentlyContinue | Select-String 'Mise à jour' | ForEach-Object { Write-Host "  journal : $_" }

# Nettoyage
Unregister-ScheduledTask -TaskName 'MyControl' -TaskPath '\MyControl\' -Confirm:$false -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'MiseAJour' -TaskPath '\MyControl\' -Confirm:$false -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
    Where-Object { $_.CommandLine -like '*MyControl-Surveillance.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
. (Join-Path $Dossier 'MyControl-Strategies.ps1')
Remove-MyControlStrategies

if ($echecs) { Write-Host "$echecs échec(s)"; exit 1 }
Write-Host 'Mise à jour : tous les tests passent.'
exit 0
