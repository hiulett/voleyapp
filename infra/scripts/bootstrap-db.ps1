# bootstrap-db.ps1
# Espera a que el SSH del VPS esté disponible (p. ej. tras un bloqueo temporal de Fail2ban),
# copia infra/db/001_bootstrap.sql y apply_bootstrap.sh al VPS, aplica el bootstrap
# (rol app_rw + RLS de prueba) y guarda las credenciales resultantes en .secrets/ (no versionado).
#
# Uso:  powershell -ExecutionPolicy Bypass -File infra\scripts\bootstrap-db.ps1 -WaitMinutes 55

param(
  [int]$WaitMinutes = 0,
  [string]$SshKey = "C:\Users\GbitCorp\.ssh\id_ed25519_matrix",
  [string]$VpsUser = "administrator",
  [string]$VpsHost = "93.127.132.53",
  [string]$CredDoc = "C:\Users\GbitCorp\Documents\credenciales-servidor.txt"
)

$ErrorActionPreference = "Stop"

$repoRoot   = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$sqlLocal   = Join-Path $repoRoot "infra\db\001_bootstrap.sql"
$shLocal    = Join-Path $repoRoot "infra\db\apply_bootstrap.sh"
$secretsDir = Join-Path $repoRoot ".secrets"
New-Item -ItemType Directory -Force $secretsDir | Out-Null
$credPath = Join-Path $secretsDir "db-credentials.local.txt"
$logPath  = Join-Path $secretsDir "bootstrap-output.txt"

if (-not (Test-Path $sqlLocal)) { throw "No existe $sqlLocal" }
if (-not (Test-Path $shLocal))  { throw "No existe $shLocal" }

# Ejecuta un programa nativo capturando stdout+stderr como texto y su código de salida.
# (Evita que el stderr de ssh/scp/psql se convierta en error terminante con ErrorActionPreference=Stop.)
function Invoke-Native {
  param([string]$Exe, [string[]]$Arguments, [string]$StdIn = $null)
  $prev = $ErrorActionPreference
  $ErrorActionPreference = "Continue"
  try {
    if ($null -ne $StdIn) {
      $lines = @($StdIn | & $Exe @Arguments 2>&1 | ForEach-Object { "$_" })
    } else {
      $lines = @(& $Exe @Arguments 2>&1 | ForEach-Object { "$_" })
    }
    $code = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $prev
  }
  return [pscustomobject]@{ Code = $code; Lines = $lines; Text = (($lines -join "`n")) }
}

# Contraseña sudo (solo se usa si 'administrator' no puede ejecutar docker directamente).
$sudoPw = $env:VOLEY_SUDO_PASSWORD
if (-not $sudoPw -and (Test-Path $CredDoc)) {
  $m = Select-String -Path $CredDoc -Pattern 'Contrasena \(sudo\):\s*(\S+)' | Select-Object -First 1
  if ($m) { $sudoPw = $m.Matches[0].Groups[1].Value }
}

$sshBase = @("-i", $SshKey, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new")
$scpBase = @("-i", $SshKey, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new")
$target  = "$VpsUser@$VpsHost"

function Test-Ssh {
  $r = Invoke-Native "ssh" ($sshBase + @($target, "echo SSH_OK"))
  return ($r.Code -eq 0 -and $r.Text -match "SSH_OK")
}

# 1) Esperar acceso SSH
$deadline = (Get-Date).AddMinutes($WaitMinutes)
$connected = $false
$attempt = 0
while ($true) {
  $attempt++
  if (Test-Ssh) { $connected = $true; break }
  if ((Get-Date) -ge $deadline) { break }
  Start-Sleep -Seconds 30
}
if (-not $connected) {
  Write-Output "SSH_BLOCKED: sin acceso SSH tras $attempt intentos / $WaitMinutes minutos. No se aplicó nada."
  exit 2
}
Write-Output "SSH_OK $(Get-Date -Format 'HH:mm:ss') (intento $attempt)"

# 2) Contraseña aleatoria para app_rw (base64url de 24 bytes = 32 caracteres)
$bytes = New-Object byte[] 24
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes); $rng.Dispose()
$appPw = [Convert]::ToBase64String($bytes).Replace('+', '-').Replace('/', '_').TrimEnd('=')

# 3) Copiar archivos al VPS
$r = Invoke-Native "ssh" ($sshBase + @($target, "mkdir -p /tmp/voley-db && rm -f /tmp/voley-db/*"))
$r = Invoke-Native "scp" ($scpBase + @($sqlLocal, $shLocal, "${target}:/tmp/voley-db/"))
if ($r.Code -ne 0) { Write-Output "UPLOAD_FAILED (scp exit $($r.Code)): $($r.Text)"; exit 3 }

# 4) Aplicar bootstrap (los secretos van por stdin, no en la línea de comandos remota)
$remote = @"
set -e
ls -la /tmp/voley-db
sed -i 's/\r`$//' /tmp/voley-db/apply_bootstrap.sh /tmp/voley-db/001_bootstrap.sql
chmod +x /tmp/voley-db/apply_bootstrap.sh
export APP_RW_PASSWORD='$appPw'
export SUDO_PASSWORD='$sudoPw'
bash /tmp/voley-db/apply_bootstrap.sh /tmp/voley-db/001_bootstrap.sql
"@
$remote = $remote -replace "`r`n", "`n"
$res  = Invoke-Native "ssh" ($sshBase + @($target, "bash -s")) -StdIn $remote
$text = $res.Text
Set-Content -Path $logPath -Value $text -Encoding UTF8

# 5) Limpiar temporales remotos (solo si salió bien; si falla se dejan para diagnóstico)
if ($res.Code -eq 0 -and $text -match "RLS_OK") {
  $null = Invoke-Native "ssh" ($sshBase + @($target, "rm -rf /tmp/voley-db"))
}

if ($res.Code -ne 0 -or $text -notmatch "RLS_OK") {
  Write-Output "BOOTSTRAP_FAILED (exit $($res.Code)). Ver $logPath"
  exit 4
}

# 6) Guardar credenciales localmente (fuera de Git)
$ctr = [regex]::Match($text, 'container=(\S+)').Groups[1].Value
$db  = [regex]::Match($text, 'POSTGRES_DB=([^\r\n]+)').Groups[1].Value.Trim()
$usr = [regex]::Match($text, 'POSTGRES_USER=([^\r\n]+)').Groups[1].Value.Trim()
$adm = [regex]::Match($text, 'POSTGRES_PASSWORD=([^\r\n]+)').Groups[1].Value.Trim()
if (-not $db)  { $db  = 'voleyapp' }
if (-not $usr) { $usr = 'voley_admin' }

$content = @"
# Credenciales locales de VoleyApp — NO versionar (excluido por .gitignore)
# Generado: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
COOLIFY_PROJECT=VoleyApp uuid=insngs0vyv1hmzvwmikiq7cc
COOLIFY_ENV=production uuid=w1wcqeygcg17sggcgkpbwi4c
COOLIFY_DB_UUID=xuss2o2v2u1u4bdt4av0azt3
CONTAINER=$ctr
DB_HOST_INTERNAL=${ctr}:5432 (red Docker 'coolify')
DB_NAME=$db
DB_SUPERUSER=$usr
DB_SUPERUSER_PASSWORD=$adm
APP_ROLE=app_rw
APP_ROLE_PASSWORD=$appPw
CONNECTION_STRING_RW=Host=$ctr;Port=5432;Database=$db;Username=app_rw;Password=$appPw
CONNECTION_STRING_MIGRATOR=Host=$ctr;Port=5432;Database=$db;Username=$usr;Password=$adm
"@
Set-Content -Path $credPath -Value $content -Encoding UTF8

Write-Output "BOOTSTRAP_OK container=$ctr credFile=$credPath logFile=$logPath"
