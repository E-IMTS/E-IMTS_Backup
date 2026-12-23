# Purge d'E-IMTS BACKUP, pour refaire une installation propre sur un PC de TEST.
#
# Le plus simple : double-clic sur purge-e-imts-backup.bat, dans le même dossier. Sinon, dans PowerShell ouvert en administrateur :
#   powershell -ExecutionPolicy Bypass -File .\purge-e-imts-backup.ps1
# Le script montre ce qu'il va supprimer et demande de taper OUI. Rien n'est récupérable ensuite.
#
# Supprimé : le logiciel, son Duplicati (programme et service), la liste des sauvegardes réglées avec leurs phrases de chiffrement
# et leurs accès au stockage, le mot de passe d'ouverture, la liaison avec l'intranet, les tâches planifiées et le raccourci.
# Jamais touché : les fichiers sauvegardés, Assistance E-IMTS, Supremo, un Duplicati installé sans E-IMTS BACKUP, et les réglages
# mis de côté par une désinstallation (C:\ProgramData\E-IMTS-archives).
# Sur un PC client, utiliser la désinstallation de Windows : elle met les réglages de côté au lieu de les effacer.
param([switch]$Oui)   # -Oui : sans question, pour les essais automatiques
$ErrorActionPreference = 'Stop'
$noms = 'E-IMTS BACKUP', 'E-IMTS Sauvegarde'   # le deuxième : avant la 1.0.0
$desinstaller = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
$reglages = "$env:ProgramData\Duplicati"
$archives = "$env:ProgramData\E-IMTS-archives"

$moi = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $moi.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {
    Write-Host 'Ouvrez PowerShell (pas « x86 ») en administrateur, puis relancez ce script.' -ForegroundColor Red
    exit 1
}

# --- E-IMTS BACKUP lui-même
$chemins = @()
foreach ($n in $noms) {
    $chemins += "$env:ProgramFiles\$n", "$desinstaller\$n"
    foreach ($lieu in 'CommonDesktopDirectory', 'CommonPrograms', 'CommonStartup') { $chemins += Join-Path ([Environment]::GetFolderPath($lieu)) "$n.lnk" }
}
$taches = @(Get-ScheduledTask -TaskPath '\' -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match "^($($noms -join '|')) - " })
$chemins = @($chemins | Where-Object { Test-Path -LiteralPath $_ })
$relie = (Test-Path -LiteralPath "$reglages\preload.json") -and (Select-String -LiteralPath "$reglages\preload.json" -Pattern '/sauvegardes/' -Quiet)
$present = [bool]($chemins + $taches) -or $relie

# --- Son Duplicati. Sans trace d'E-IMTS BACKUP, un Duplicati trouvé ici n'est pas le nôtre : il est gardé.
$produits = @(Get-ItemProperty "$desinstaller\*" -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -eq 'Duplicati' -and $_.PSChildName -match '^\{[0-9A-Fa-f-]{36}\}$' })
$service = Get-Service 'Duplicati' -ErrorAction SilentlyContinue
$dossiers = @()
if ($present) {
    $etat = Get-ItemProperty 'HKLM:\SOFTWARE\DuplicatiTeam\Duplicati\InstallState' -ErrorAction SilentlyContinue
    # Garde-fou : seulement un dossier « Duplicati... », jamais la racine d'un disque
    $dossiers = @(@($etat.InstallLocation, "$env:ProgramFiles\Duplicati 2") | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') } |
        Select-Object -Unique | Where-Object { (Split-Path $_ -Leaf) -like 'Duplicati*' -and (Test-Path -LiteralPath $_) })
    $chemins += $dossiers
    $chemins += @($reglages, "$env:SystemRoot\System32\config\systemprofile\AppData\Local\Duplicati", 'HKLM:\SOFTWARE\DuplicatiTeam' |
        Where-Object { Test-Path -LiteralPath $_ })
} elseif ($produits -or $service) {
    Write-Host "Duplicati est sur ce PC, mais pas E-IMTS BACKUP : il est gardé, avec ses réglages." -ForegroundColor Cyan
    $produits = @(); $service = $null
}

# --- Traces dans les sessions Windows : la fenêtre, ses journaux, le Duplicati téléchargé par l'installateur
$profils = @(Get-CimInstance Win32_UserProfile | Where-Object { -not $_.Special -and $_.LocalPath } | ForEach-Object { $_.LocalPath })
$temporaires = @("$env:SystemRoot\Temp", "$env:SystemRoot\SystemTemp")
foreach ($p in $profils) {
    $temporaires += "$p\AppData\Local\Temp"
    $chemins += @($noms | ForEach-Object { "$p\AppData\Local\$_" } | Where-Object { Test-Path -LiteralPath $_ })
}
foreach ($t in $temporaires) {
    $chemins += @(Get-ChildItem -LiteralPath $t -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -in ($noms | ForEach-Object { "$_.log" }) -or $_.Name -like 'duplicati-*-win-x64-gui.msi' } | ForEach-Object { $_.FullName })
}

function Programmes {
    # Nos programmes et ceux de notre Duplicati, reconnus par leur dossier
    $racines = @($noms | ForEach-Object { "$env:ProgramFiles\$_" }) + $dossiers
    Get-CimInstance Win32_Process | Where-Object { $e = $_.ExecutablePath; $e -and ($racines | Where-Object { $e -like "$_\*" }) }
}

if (-not ($chemins + $taches + $produits) -and -not $service) {
    Write-Host "Rien à supprimer : E-IMTS BACKUP n'est pas sur ce PC."
    if (Test-Path -LiteralPath $archives) { Write-Host "Des réglages mis de côté par une désinstallation sont gardés dans $archives." -ForegroundColor Cyan }
    exit 0
}
Write-Host "`nCe script va fermer :" -ForegroundColor Yellow
@(Programmes) | ForEach-Object { Write-Host "  $($_.Name) ($($_.ProcessId))" }
Write-Host 'et supprimer définitivement :' -ForegroundColor Yellow
$produits | ForEach-Object { Write-Host "  Duplicati $($_.DisplayVersion), celui d'E-IMTS BACKUP" }
if ($service) { Write-Host '  service Windows Duplicati' }
$taches | ForEach-Object { Write-Host "  tâche planifiée $($_.TaskName)" }
$chemins | ForEach-Object { Write-Host "  $_" }
if ($chemins -contains $reglages) {
    Write-Host "`nATTENTION : les phrases de chiffrement et les accès au stockage (S3...) réglés sur ce PC vont être effacés." -ForegroundColor Red
    Write-Host "Les fichiers déjà sauvegardés restent, mais sans leur phrase de chiffrement PERSONNE ne pourra les relire." -ForegroundColor Red
    Write-Host "Si une de ces sauvegardes compte, vérifiez d'abord que sa phrase est dans votre gestionnaire de mots de passe." -ForegroundColor Red
}
if (Test-Path -LiteralPath $archives) { Write-Host "`nGardé : les réglages mis de côté par une désinstallation, dans $archives." -ForegroundColor Cyan }
if (-not $Oui -and (Read-Host "`nTapez OUI pour continuer") -cne 'OUI') { Write-Host 'Annulé, rien de supprimé.'; exit 0 }

# --- Arrêter : les tâches d'abord, sinon la réparation automatique remettrait tout
$ErrorActionPreference = 'Continue'
foreach ($t in $taches) {
    Stop-ScheduledTask -InputObject $t -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -InputObject $t -Confirm:$false
}
if ($service) { Stop-Service $service.Name -Force -ErrorAction SilentlyContinue }
foreach ($essai in 1..3) {
    foreach ($p in @(Programmes)) { & "$env:SystemRoot\System32\taskkill.exe" /F /T /PID $p.ProcessId 2>&1 | Out-Null }
    Start-Sleep 1
}
$restent = @(Programmes)
if ($restent) {
    Write-Host "Windows refuse de fermer : $(($restent | ForEach-Object { $_.Name }) -join ', ')." -ForegroundColor Red
    Write-Host 'Redémarrez le PC, puis relancez ce script. Les réglages et les programmes sont encore là.'
    exit 1
}

# --- Supprimer : Duplicati par Windows, puis le reste
foreach ($d in $produits) {
    $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/x $($d.PSChildName) /qn /norestart"
    if ($p.ExitCode -notin 0, 3010) {
        Write-Host "Windows n'arrive pas à désinstaller Duplicati (code $($p.ExitCode)). Les réglages sont encore là." -ForegroundColor Red
        Write-Host "Redémarrez le PC et relancez ce script. Si le message revient, désinstallez E-IMTS BACKUP depuis les programmes de Windows : c'est prévu pour ce cas."
        exit 1
    }
}
if (Get-Service 'Duplicati' -ErrorAction SilentlyContinue | Where-Object { $service }) { & "$env:SystemRoot\System32\sc.exe" delete Duplicati | Out-Null }
foreach ($essai in 1..5) {   # Windows met quelques secondes à lâcher les fichiers d'un programme fermé
    $reste = @($chemins | Where-Object { Test-Path -LiteralPath $_ })
    if (-not $reste) { break }
    foreach ($c in $reste) { Remove-Item -LiteralPath $c -Recurse -Force -ErrorAction SilentlyContinue }
    Start-Sleep 1
}

$reste = @($chemins | Where-Object { Test-Path -LiteralPath $_ })
if ($service -and (Get-Service 'Duplicati' -ErrorAction SilentlyContinue)) { $reste += 'service Windows Duplicati' }
$reste += @($taches | Where-Object { Get-ScheduledTask -TaskPath '\' -TaskName $_.TaskName -ErrorAction SilentlyContinue } | ForEach-Object { "tâche planifiée $($_.TaskName)" })
if ($reste) {
    Write-Host "`nPas supprimé (redémarrez, puis relancez ce script) :" -ForegroundColor Red
    $reste | ForEach-Object { Write-Host "  $_" }
    exit 1
}
Write-Host "`nTout est supprimé. Redémarrez le PC, puis lancez « Installer E-IMTS BACKUP.exe »." -ForegroundColor Green
Write-Host "Dans l'intranet, le PC reste dans la liste. Pour le relier de nouveau : Sauvegardes › PC reliés, ouvrez le PC, puis « Nouveau code »."
exit 0
