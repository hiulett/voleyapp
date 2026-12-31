# seed-demo.ps1
# Crea una academia de demostración con un usuario de acceso para la app de cancha:
#   - Academia "Academia Demo Voley" con administrador/entrenador: entrenador@voleyapp.local / DemoVoley2027
#   - Categoría Sub-15, equipo "Delfines" y 3 jugadoras activas (con acudiente y consentimiento)
#   - Cuota mensual activa "Balón de práctica" con reglas aceptadas y cargos generados
#
# Uso: powershell -File infra\scripts\seed-demo.ps1 -PlatformAdminEmail admin@voleyapp.local -PlatformAdminPassword '<password>'

param(
  [string]$BaseUrl = "https://api.voleyapp.93.127.132.53.sslip.io",
  [Parameter(Mandatory = $true)][string]$PlatformAdminEmail,
  [Parameter(Mandatory = $true)][string]$PlatformAdminPassword,
  [string]$DemoEmail = "entrenador@voleyapp.local",
  [string]$DemoPassword = "DemoVoley2027",
  [string]$AcademyName = "Academia Demo Voley",
  [string]$Slug = "demo-voley"
)

$ErrorActionPreference = "Stop"

function CallApi {
  param([string]$Method, [string]$Path, $Body = $null, [string]$Token = $null, [string]$AcademyId = $null)
  $headers = @{}
  if ($Token) { $headers["Authorization"] = "Bearer $Token" }
  if ($AcademyId) { $headers["X-Academy-Id"] = $AcademyId }
  $params = @{ Method = $Method; Uri = "$BaseUrl$Path"; Headers = $headers; TimeoutSec = 40; UseBasicParsing = $true }
  if ($null -ne $Body) {
    $params["Body"] = [System.Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 10))
    $params["ContentType"] = "application/json; charset=utf-8"
  }
  try {
    $resp = Invoke-WebRequest @params
    $json = $null
    if ($resp.Content) { $json = $resp.Content | ConvertFrom-Json }
    return [pscustomobject]@{ Status = [int]$resp.StatusCode; Json = $json }
  } catch {
    $r = $_.Exception.Response
    if ($r) {
      $code = [int]$r.StatusCode
      $sr = New-Object IO.StreamReader($r.GetResponseStream())
      $text = $sr.ReadToEnd()
      $json = $null
      try { if ($text) { $json = $text | ConvertFrom-Json } } catch { $json = $text }
      return [pscustomobject]@{ Status = $code; Json = $json }
    }
    throw
  }
}

function Fail([string]$msg) { Write-Output "ERROR: $msg"; exit 1 }

$today = [DateTime]::UtcNow.Date.ToString("yyyy-MM-dd")

$login = CallApi "POST" "/api/v1/auth/login" @{ email = $PlatformAdminEmail; password = $PlatformAdminPassword; deviceId = "seed-demo" }
if ($login.Status -ne 200) { Fail "login de plataforma falló ($($login.Status))" }
$pt = $login.Json.accessToken

$created = CallApi "POST" "/api/v1/platform/academies" @{ name = $AcademyName; slug = $Slug; adminEmail = $DemoEmail } $pt
if ($created.Status -eq 409) {
  $existing = CallApi "POST" "/api/v1/auth/login" @{ email = $DemoEmail; password = $DemoPassword; deviceId = "seed-demo" }
  if ($existing.Status -eq 200) {
    Write-Output "La academia demo ya existía. Acceso: $DemoEmail / $DemoPassword (academia $($existing.Json.memberships[0].academyId))"
    exit 0
  }
  Fail "la academia '$Slug' ya existe y el acceso demo no coincide ($($existing.Status))"
}
if ($created.Status -ne 201) { Fail "no se pudo crear la academia ($($created.Status)): $($created.Json | ConvertTo-Json -Compress)" }

$academyId = $created.Json.id
$accept = CallApi "POST" "/api/v1/invitations/accept" @{ token = $created.Json.adminInvitation.token; fullName = "Entrenador Demo"; password = $DemoPassword; deviceId = "seed-demo" }
if ($accept.Status -ne 200) { Fail "no se pudo aceptar la invitación del administrador ($($accept.Status))" }
$admin = $accept.Json.accessToken

$cat = CallApi "POST" "/api/v1/categories" @{ name = "Sub-15"; sortOrder = 1 } $admin $academyId
$team = CallApi "POST" "/api/v1/teams" @{ categoryId = $cat.Json.id; name = "Delfines"; seasonLabel = "2027" } $admin $academyId
$teamId = $team.Json.id

$players = @(
  @{ fullName = "Ana Demo"; birthDate = "2012-03-15"; jerseyNumber = 7; position = "Colocadora" },
  @{ fullName = "Bea Demo"; birthDate = "2012-06-20"; jerseyNumber = 9; position = "Receptora" },
  @{ fullName = "Carla Demo"; birthDate = "2013-01-10"; jerseyNumber = 11; position = "Central" }
)
$guardianTokens = @()
$playerCount = 0
foreach ($p in $players) {
  $pl = CallApi "POST" "/api/v1/players" @{ fullName = $p.fullName; birthDate = $p.birthDate; jerseyNumber = $p.jerseyNumber; position = $p.position; teamId = $teamId } $admin $academyId
  if ($pl.Status -ne 201) { Fail "no se pudo crear la jugadora $($p.fullName) ($($pl.Status))" }
  $playerCount++
  $gEmail = "acudiente$playerCount@voleyapp.local"
  $inv = CallApi "POST" "/api/v1/invitations" @{ email = $gEmail; role = "Guardian"; playerId = $pl.Json.id; relationship = "Madre" } $admin $academyId
  $gAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $inv.Json.token; fullName = "Acudiente $playerCount Demo"; password = $DemoPassword; deviceId = "seed-demo" }
  if ($gAcc.Status -ne 200) { Fail "no se pudo aceptar la invitación del acudiente $gEmail ($($gAcc.Status))" }
  $consent = CallApi "POST" "/api/v1/players/$($pl.Json.id)/consents" @{ type = "DataProcessing"; policyVersion = "v1"; textHash = "sha256:demo-consentimiento" } $gAcc.Json.accessToken $academyId
  if ($consent.Status -ne 201) { Fail "no se pudo registrar el consentimiento de $($p.fullName) ($($consent.Status))" }
  $guardianTokens += $gAcc.Json.accessToken
}

# Cuota mensual activa con reglas aceptadas por los acudientes
$fee = CallApi "POST" "/api/v1/fees" @{
  teamId = $teamId; name = "Balón de práctica"; purpose = "Comprar un balón nuevo para los entrenamientos del equipo"
  amount = 5; frequency = "Monthly"; startsOn = $today; goalAmount = 25; goalDescription = "Un balón"
  rulesText = "Aporte mensual de B/.5 por jugadora para comprar un balón para el equipo. El dinero se administra en la caja de la cuota y se rinde al equipo."
  deliveryMethod = "Manual"; ballPrice = 25
} $admin $academyId
$feeId = $fee.Json.id
if ($fee.Status -eq 201) {
  $add = CallApi "POST" "/api/v1/fees/$feeId/participants" @{ teamId = $teamId } $admin $academyId
  $act = CallApi "POST" "/api/v1/fees/$feeId/activate" $null $admin $academyId
  $detail = CallApi "GET" "/api/v1/fees/$feeId" $null $admin $academyId
  $parts = @($detail.Json.participants)
  for ($i = 0; $i -lt $parts.Count; $i++) {
    $acc = CallApi "POST" "/api/v1/fees/$feeId/participants/$($parts[$i].id)/accept-rules" @{ ruleVersion = 1; rulesTextHash = "sha256:reglas-demo" } $guardianTokens[$i] $academyId
    if ($acc.Status -ne 200) { Write-Output "AVISO: no se pudo aceptar reglas de $($parts[$i].playerName) ($($acc.Status))" }
  }
}

Write-Output "DEMO_OK academia=$academyId equipo=$teamId jugadoras=$playerCount cuota=$feeId"
Write-Output "ACCESO: $DemoEmail / $DemoPassword"
