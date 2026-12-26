# Tests lancés par GitHub Actions sur un vrai Windows (Chrome, Edge et Firefox y sont installés).
$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
. (Join-Path $racine 'MyControl-Detection.ps1')
. (Join-Path $racine 'MyControl-Strategies.ps1')
$echecs = 0

function Test-Cas([string]$Chemin, [bool]$AttenduInterdit) {
    if (-not (Test-Path -LiteralPath $Chemin)) { Write-Host "ABSENT   $Chemin"; return }
    $nom = [IO.Path]::GetFileNameWithoutExtension($Chemin)
    $v = Test-NavigateurInterdit $Chemin $nom
    $ok = ($v -eq $AttenduInterdit)
    $etiquette = if ($v) { 'bloqué ' } else { 'autorisé' }
    Write-Host ("{0}  {1}  {2}" -f $(if ($ok) { 'OK  ' } else { 'ECHEC' }), $etiquette, $Chemin)
    if (-not $ok) { $script:echecs++ }
}

# Petit programme NON signé, pour simuler des copies portables (notepad.exe, lui, est signé par Microsoft).
$nonSigne = Join-Path $env:RUNNER_TEMP 'nonsigne.exe'
Add-Type -TypeDefinition 'public static class P { public static void Main() { } }' `
    -OutputAssembly $nonSigne -OutputType ConsoleApplication
function New-FauxProgramme([string]$Chemin) {
    New-Item -ItemType Directory -Force (Split-Path -Parent $Chemin) | Out-Null
    Copy-Item $nonSigne $Chemin -Force
}

$pf = $env:ProgramFiles; $pf86 = ${env:ProgramFiles(x86)}
# Navigateurs autorisés : Chrome et Edge
Test-Cas "$pf\Google\Chrome\Application\chrome.exe" $false
Test-Cas "$pf86\Microsoft\Edge\Application\msedge.exe" $false
Test-Cas "$pf\Microsoft\Edge\Application\msedge.exe" $false
Get-ChildItem "$pf86\Microsoft\Edge\Application" -Recurse -Include identity_helper.exe, pwahelper.exe, msedge_proxy.exe -ErrorAction SilentlyContinue |
    ForEach-Object { Test-Cas $_.FullName $false }
# Navigateurs interdits
Test-Cas "$pf\Mozilla Firefox\firefox.exe" $true
New-FauxProgramme (Join-Path $env:RUNNER_TEMP 'atlas\ChatGPT Atlas.exe')
Test-Cas (Join-Path $env:RUNNER_TEMP 'atlas\ChatGPT Atlas.exe') $true
foreach ($n in 'SamsungInternet', 'SamsungBrowser', 'SamsungInternetUwpComponent') {
    New-FauxProgramme (Join-Path $env:RUNNER_TEMP "samsung\$n.exe")
    Test-Cas (Join-Path $env:RUNNER_TEMP "samsung\$n.exe") $true
}
New-FauxProgramme (Join-Path $env:RUNNER_TEMP 'ie\iexplore.exe')
Test-Cas (Join-Path $env:RUNNER_TEMP 'ie\iexplore.exe') $true
# Chromium « portable » renommé : une copie de Chrome non signée doit être bloquée
$faux = Join-Path $env:RUNNER_TEMP 'portable'
New-FauxProgramme (Join-Path $faux 'navigo.exe')
New-Item -ItemType File -Force (Join-Path $faux '120.0.1.2\chrome.dll') | Out-Null
Test-Cas (Join-Path $faux 'navigo.exe') $true
# X et Telegram (appli de bureau) : bloqués en entier
$tg = Join-Path $env:RUNNER_TEMP 'Telegram Desktop'
New-Item -ItemType Directory -Force $tg | Out-Null
Copy-Item "$env:windir\System32\notepad.exe" (Join-Path $tg 'Telegram.exe')
Test-Cas (Join-Path $tg 'Telegram.exe') $true
Copy-Item "$env:windir\System32\notepad.exe" (Join-Path $tg 'Unigram.exe')
Test-Cas (Join-Path $tg 'Unigram.exe') $true
# Applis d'IA : autorisées ; navigateurs IA (moteur Chromium embarqué) : bloqués
$ia = Join-Path $env:RUNNER_TEMP 'IA'
New-Item -ItemType Directory -Force $ia | Out-Null
foreach ($n in 'Claude', 'ChatGPT', 'Copilot', 'Perplexity', 'Cursor', 'ollama app') {
    Copy-Item "$env:windir\System32\notepad.exe" (Join-Path $ia "$n.exe")
    Test-Cas (Join-Path $ia "$n.exe") $false
}
$comet = Join-Path $env:RUNNER_TEMP 'Comet'
New-Item -ItemType Directory -Force $comet | Out-Null
New-FauxProgramme (Join-Path $comet 'perplexity.exe')
New-Item -ItemType File -Force (Join-Path $comet '140.0.1.0\chrome.dll') | Out-Null
Test-Cas (Join-Path $comet 'perplexity.exe') $true
# Copilot avec son Edge intégré (programme signé Microsoft + msedge.dll) : autorisé
$copilot = Join-Path $env:RUNNER_TEMP 'Copilot'
New-Item -ItemType Directory -Force $copilot | Out-Null
Copy-Item "$pf86\Microsoft\Edge\Application\msedge.exe" (Join-Path $copilot 'Copilot.exe') -ErrorAction SilentlyContinue
New-Item -ItemType File -Force (Join-Path $copilot '140.0.1.0\msedge.dll') | Out-Null
Test-Cas (Join-Path $copilot 'Copilot.exe') $false
# Logiciel signé par son éditeur qui embarque un moteur (ChatGPT, Steam, jeux...) : autorisé.
# Ici git.exe (signé) posé à côté d'un chrome.dll.
$logiciel = Join-Path $env:RUNNER_TEMP 'LogicielSigne'
New-Item -ItemType Directory -Force $logiciel | Out-Null
Copy-Item (Get-Command git.exe).Source (Join-Path $logiciel 'MonLogiciel.exe')
New-Item -ItemType File -Force (Join-Path $logiciel 'chrome.dll') | Out-Null
Write-Host "Signature de git.exe : $(Get-Signataire (Join-Path $logiciel 'MonLogiciel.exe'))"
Test-Cas (Join-Path $logiciel 'MonLogiciel.exe') $false
# Même chose sans signature : bloqué (ce pourrait être un Chromium portable)
New-FauxProgramme (Join-Path $env:RUNNER_TEMP 'IAportable\ChatGPT.exe')
New-Item -ItemType File -Force (Join-Path $env:RUNNER_TEMP 'IAportable\chrome.dll') | Out-Null
Test-Cas (Join-Path $env:RUNNER_TEMP 'IAportable\ChatGPT.exe') $true
# Désinstalleur d'Opera : autorisé seulement s'il est signé par Opera ET lancé avec --uninstall
$op = Join-Path $env:RUNNER_TEMP 'Opera'
New-FauxProgramme (Join-Path $op 'opera.exe')
$cheminOp = Join-Path $op 'opera.exe'
$casDesinst = @(
    @($cheminOp, 'opera', "`"$cheminOp`" --uninstall", $false),       # non signé : refusé
    @($cheminOp, 'opera', "`"$cheminOp`"", $false),                   # sans --uninstall : refusé
    @($cheminOp, 'opera', "`"$cheminOp`" --uninstallx", $false),
    @("$env:windir\System32\notepad.exe", 'notepad', 'notepad.exe --uninstall', $false)  # autre nom : refusé
)
foreach ($c in $casDesinst) {
    $v = Test-DesinstallationOpera $c[0] $c[1] $c[2]
    $ok = ($v -eq $c[3])
    Write-Host ("{0}  désinstallation {1}  {2}" -f $(if ($ok) { 'OK  ' } else { 'ECHEC' }), $(if ($v) { 'autorisée' } else { 'refusée ' }), $c[2])
    if (-not $ok) { $echecs++ }
}
if (-not ((Get-LigneCommande $PID) -match 'powershell')) { Write-Host 'ECHEC lecture ligne de commande'; $echecs++ }
# Programmes ordinaires
Test-Cas "$env:windir\System32\notepad.exe" $false
Test-Cas "$env:windir\explorer.exe" $false
Test-Cas (Get-Command powershell.exe).Source $false
Test-Cas (Get-Command git.exe).Source $false
Get-ChildItem "$pf86\Microsoft\EdgeWebView\Application" -Recurse -Filter msedgewebview2.exe -ErrorAction SilentlyContinue |
    Select-Object -First 1 | ForEach-Object { Test-Cas $_.FullName $false }
Get-ChildItem "$pf86\Microsoft\EdgeUpdate" -Filter MicrosoftEdgeUpdate.exe -ErrorAction SilentlyContinue |
    Select-Object -First 1 | ForEach-Object { Test-Cas $_.FullName $false }

# Stratégies : écriture, lecture, retrait
$n = Set-MyControlStrategies
Write-Host "Stratégies écrites : $n"
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome').IncognitoModeAvailability -ne 1) { Write-Host 'ECHEC Chrome'; $echecs++ }
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Edge').InPrivateModeAvailability -ne 1) { Write-Host 'ECHEC Edge InPrivate'; $echecs++ }
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\URLBlocklist').'1' -ne 'x.com') { Write-Host 'ECHEC Edge : liste de sites'; $echecs++ }
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\OpenAI\Codex').IncognitoModeAvailability -ne 1) { Write-Host 'ECHEC ChatGPT'; $echecs++ }
# Les notifications des sites restent autorisées (l'ancien réglage qui les interdisait est retiré).
New-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Name 'DefaultNotificationsSetting' -Value 2 -PropertyType DWord -Force | Out-Null
Set-MyControlStrategies | Out-Null
foreach ($c in 'Google\Chrome', 'Microsoft\Edge', 'OpenAI\Codex') {
    if ($null -ne (Get-ItemProperty "HKLM:\SOFTWARE\Policies\$c").DefaultNotificationsSetting) { Write-Host "ECHEC notifications $c"; $echecs++ }
}
$listeChrome = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome\URLBlocklist').PSObject.Properties |
    Where-Object { $_.Name -match '^\d+$' } | ForEach-Object { $_.Value }
Write-Host "Chrome bloque : $($listeChrome -join ', ')"
if ($listeChrome -contains '*') { Write-Host 'ECHEC Chrome entièrement bloqué !'; $echecs++ }
if (-not ($listeChrome -contains 'x.com' -and $listeChrome -contains 'telegram.org')) { Write-Host 'ECHEC X/Telegram non bloqués dans Chrome'; $echecs++ }
foreach ($c in 'Google\Chrome', 'Microsoft\Edge', 'OpenAI\Codex') {
    $v = (Get-ItemProperty "HKLM:\SOFTWARE\Policies\$c\URLBlocklist").PSObject.Properties | ForEach-Object { $_.Value }
    foreach ($site in 'tube8.com', 'toonfr.com') { if ($v -notcontains $site) { Write-Host "ECHEC $site non bloqué ($c)"; $echecs++ } }
}
foreach ($c in 'Google\Chrome', 'Microsoft\Edge', 'OpenAI\Codex') {
    $v = (Get-ItemProperty "HKLM:\SOFTWARE\Policies\$c\URLBlocklist").PSObject.Properties | ForEach-Object { $_.Value }
    foreach ($site in 'pornhub.com', 'xvideos.com', 'xxx') { if ($v -notcontains $site) { Write-Host "ECHEC $site non bloqué ($c)"; $echecs++ } }
    if ((Get-ItemProperty "HKLM:\SOFTWARE\Policies\$c").DnsOverHttpsTemplates -notmatch 'family') { Write-Host "ECHEC DNS familial ($c)"; $echecs++ }
}
if ((Set-MyControlStrategies) -ne 0) { Write-Host 'ECHEC : réécriture inutile'; $echecs++ }

# Essai réel : Chrome et Edge refusent-ils la page de test « adulte » de Cloudflare et les .xxx,
# tout en ouvrant un site normal ?
function Get-Page([string]$Exe, [string]$Url) {
    $profil = Join-Path $env:TEMP ('mc-' + [guid]::NewGuid())
    $sortie = "$profil.txt"
    $p = Start-Process $Exe -PassThru -RedirectStandardOutput $sortie -RedirectStandardError "$profil.err" -ArgumentList `
        '--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$profil", '--timeout=15000', '--dump-dom', $Url
    if (-not $p.WaitForExit(60000)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    return [string](Get-Content $sortie -Raw -ErrorAction SilentlyContinue)
}
foreach ($exe in "$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "$pf86\Microsoft\Edge\Application\msedge.exe") {
    if (-not (Test-Path $exe)) { Write-Host "Absent, non testé : $exe"; continue }
    $nom = Split-Path $exe -Leaf
    foreach ($essai in @(@('https://example.com/', ''), @('https://nic.xxx/', 'ERR_BLOCKED_BY_ADMINISTRATOR'),
            @('https://nudity.testcategory.com/', 'ERR_'))) {
        $page = Get-Page $exe $essai[0]
        $code = [regex]::Match($page, 'ERR_[A-Z_]+').Value
        Write-Host "$nom $($essai[0]) -> $($page.Length) caractères $code"
        if ($essai[1]) { $ok = $code -like "$($essai[1])*" } else { $ok = $page -match 'Example Domain' }
        if (-not $ok) { Write-Host "ECHEC essai réel $nom $($essai[0])"; $echecs++ }
    }
}
Remove-MyControlStrategies
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome' -ErrorAction SilentlyContinue).IncognitoModeAvailability) { Write-Host 'ECHEC retrait'; $echecs++ }
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome\URLBlocklist' -ErrorAction SilentlyContinue).'1') { Write-Host 'ECHEC retrait liste Chrome'; $echecs++ }

# Désactivation : code seulement entre 4h et 5h, au moins 10 min après la demande
. (Join-Path $racine 'Desactiver-MyControl.ps1') -FonctionsSeulement
function D([string]$s) { [datetime]::ParseExact($s, 'yyyy-MM-dd HH:mm', $null) }
$casCode = @(
    @('2026-11-27 22:00', '2026-11-27 22:05', '2026-11-28 04:00'),   # le soir -> 4h le lendemain
    @('2026-11-28 02:00', '2026-11-28 02:30', '2026-11-28 04:00'),   # la nuit -> 4h le jour même
    @('2026-11-28 04:20', '2026-11-28 04:21', '2026-11-28 04:30'),   # pendant la plage -> +10 min
    @('2026-11-28 04:55', '2026-11-28 04:56', '2026-11-29 04:00'),   # trop tard -> lendemain
    @('2026-11-28 10:00', '2026-11-28 10:00', '2026-11-29 04:00')    # matin -> lendemain
)
foreach ($c in $casCode) {
    $obtenu = Get-DebutCode (D $c[0]) (D $c[1])
    $ok = $obtenu -eq (D $c[2])
    Write-Host ("{0}  demande {1} -> code {2:yyyy-MM-dd HH:mm}" -f $(if ($ok) { 'OK  ' } else { 'ECHEC' }), $c[0], $obtenu)
    if (-not $ok) { $echecs++ }
}
if (Test-CodeDisponible (D '2026-11-28 04:00') (D '2026-11-28 05:00')) { Write-Host 'ECHEC 5h00 acceptée'; $echecs++ }
if (Test-CodeDisponible (D '2026-11-28 04:00') (D '2026-11-28 04:05')) { Write-Host 'ECHEC moins de 10 min'; $echecs++ }
if (-not (Test-CodeDisponible (D '2026-11-27 23:00') (D '2026-11-28 04:59'))) { Write-Host 'ECHEC 4h59 refusée'; $echecs++ }

# Contournements : Windows Sandbox et WSLg (applis graphiques Linux) bloqués, même signés par Microsoft
New-FauxProgramme (Join-Path $env:RUNNER_TEMP 'sandbox\WindowsSandbox.exe')
Test-Cas (Join-Path $env:RUNNER_TEMP 'sandbox\WindowsSandbox.exe') $true
New-FauxProgramme (Join-Path $env:RUNNER_TEMP 'WSL\msrdc.exe')
Test-Cas (Join-Path $env:RUNNER_TEMP 'WSL\msrdc.exe') $true
Test-Cas "$env:windir\System32\mstsc.exe" $false   # Bureau à distance : pas touché

# Heure fiable : vient d'Internet et est convertie en heure de Paris, quel que soit le fuseau du PC
. (Join-Path $racine 'MyControl-Heure.ps1')
$hiver = ConvertTo-HeureParis ([datetime]::new(2026, 12, 18, 3, 30, 0, [DateTimeKind]::Utc))
if ($hiver.Hour -ne 4 -or $hiver.Minute -ne 30) { Write-Host "ECHEC Paris hiver : $hiver"; $echecs++ }
$ete = ConvertTo-HeureParis ([datetime]::new(2026, 7, 1, 2, 15, 0, [DateTimeKind]::Utc))
if ($ete.Hour -ne 4) { Write-Host "ECHEC Paris été : $ete"; $echecs++ }
$reseau = Get-HeureUtcFiable
if ($null -eq $reseau) { Write-Host 'ECHEC aucune heure Internet' ; $echecs++ }
elseif ([Math]::Abs(([datetime]::UtcNow - $reseau).TotalMinutes) -gt 5) { Write-Host "ECHEC heure Internet incohérente : $reseau"; $echecs++ }
else { Write-Host "OK    heure Internet : $($reseau.ToString('u')) (Paris : $((Get-HeureParisFiable).ToString('HH:mm')))" }

if ($echecs) { Write-Host "$echecs échec(s)"; exit 1 }
Write-Host 'Tous les tests passent.'
