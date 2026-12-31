# smoke-phase1.ps1
# Prueba de humo end-to-end de la Fase 1 contra un API desplegado:
#   auth por invitación, roles/alcance, consentimiento + activación, datos médicos restringidos,
#   aislamiento entre academias, solicitudes de datos, auditoría y rotación de refresh tokens.
#
# Uso:
#   powershell -ExecutionPolicy Bypass -File infra\scripts\smoke-phase1.ps1 `
#     -PlatformAdminEmail admin@voleyapp.local -PlatformAdminPassword '<password>' `
#     [-BaseUrl https://api.voleyapp.93.127.132.53.sslip.io]

param(
  [string]$BaseUrl = "https://api.voleyapp.93.127.132.53.sslip.io",
  [Parameter(Mandatory = $true)][string]$PlatformAdminEmail,
  [Parameter(Mandatory = $true)][string]$PlatformAdminPassword
)

$ErrorActionPreference = "Stop"
$script:failures = 0

function CallApi {
  param([string]$Method, [string]$Path, $Body = $null, [string]$Token = $null, [string]$AcademyId = $null)
  $headers = @{}
  if ($Token) { $headers["Authorization"] = "Bearer $Token" }
  if ($AcademyId) { $headers["X-Academy-Id"] = $AcademyId }
  $params = @{ Method = $Method; Uri = "$BaseUrl$Path"; Headers = $headers; TimeoutSec = 30; UseBasicParsing = $true }
  if ($null -ne $Body) {
    $params["Body"] = [System.Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 8))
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

function Check {
  param([string]$Name, [bool]$Condition, [string]$Detail = "")
  if ($Condition) {
    Write-Output "OK    $Name"
  } else {
    $script:failures++
    Write-Output "FAIL  $Name $Detail"
  }
}

$ts = Get-Date -Format "HHmmss"
$userPassword = "Smoke-" + [Guid]::NewGuid().ToString("N").Substring(0, 14)
$device = "smoke-" + $ts

# 1) Login de administrador de plataforma
$login = CallApi "POST" "/api/v1/auth/login" @{ email = $PlatformAdminEmail; password = $PlatformAdminPassword; deviceId = $device }
Check "login plataforma 200" ($login.Status -eq 200) "status=$($login.Status)"
$platformToken = $login.Json.accessToken

$badLogin = CallApi "POST" "/api/v1/auth/login" @{ email = $PlatformAdminEmail; password = "incorrecta-123"; deviceId = $device }
Check "login con contraseña incorrecta = 401" ($badLogin.Status -eq 401) "status=$($badLogin.Status)"

# 2) Crear dos academias (A y B) con su invitación de administrador
function New-Academy {
  param([string]$Suffix)
  $email = "admin-$Suffix-$ts@voleyapp.local"
  $res = CallApi "POST" "/api/v1/platform/academies" @{ name = "Academia Smoke $Suffix $ts"; slug = "smoke-$Suffix-$ts"; adminEmail = $email } $platformToken
  Check "crear academia $Suffix = 201" ($res.Status -eq 201) "status=$($res.Status)"
  $accept = CallApi "POST" "/api/v1/invitations/accept" @{ token = $res.Json.adminInvitation.token; fullName = "Admin $Suffix"; password = $userPassword; deviceId = $device }
  Check "aceptar invitación admin $Suffix = 200" ($accept.Status -eq 200) "status=$($accept.Status)"
  return [pscustomobject]@{
    Id = $res.Json.id
    AdminToken = $accept.Json.accessToken
    AdminEmail = $email
    AdminInvitationToken = $res.Json.adminInvitation.token
    AdminUserId = $accept.Json.userId
  }
}

$a = New-Academy "a"
$b = New-Academy "b"

$reuse = CallApi "POST" "/api/v1/invitations/accept" @{ token = $a.AdminInvitationToken; fullName = "Admin A"; password = $userPassword; deviceId = $device }
Check "reutilizar invitación = 409" ($reuse.Status -eq 409) "status=$($reuse.Status)"

$noHeader = CallApi "GET" "/api/v1/categories" $null $a.AdminToken
Check "sin X-Academy-Id = 400" ($noHeader.Status -eq 400) "status=$($noHeader.Status)"

$notMember = CallApi "GET" "/api/v1/categories" $null $a.AdminToken $b.Id
Check "admin A con academia B = 403" ($notMember.Status -eq 403) "status=$($notMember.Status)"

$nonAdmin = CallApi "POST" "/api/v1/platform/academies" @{ name = "X"; slug = "x-$ts"; adminEmail = "x@voleyapp.local" } $a.AdminToken
Check "admin de academia en endpoints de plataforma = 403" ($nonAdmin.Status -eq 403) "status=$($nonAdmin.Status)"

# 3) Estructura: categoría, equipos y jugadora (A)
$cat = CallApi "POST" "/api/v1/categories" @{ name = "Sub-15"; sortOrder = 1 } $a.AdminToken $a.Id
Check "crear categoría = 201" ($cat.Status -eq 201) "status=$($cat.Status)"
$team1 = CallApi "POST" "/api/v1/teams" @{ categoryId = $cat.Json.id; name = "Águilas"; seasonLabel = "2027" } $a.AdminToken $a.Id
Check "crear equipo 1 = 201" ($team1.Status -eq 201) "status=$($team1.Status)"
$team2 = CallApi "POST" "/api/v1/teams" @{ categoryId = $cat.Json.id; name = "Cóndores"; seasonLabel = "2027" } $a.AdminToken $a.Id
Check "crear equipo 2 = 201" ($team2.Status -eq 201) "status=$($team2.Status)"

$player = CallApi "POST" "/api/v1/players" @{
  fullName = "Ana Smoke"; birthDate = "2012-05-10"; position = "Colocadora"; jerseyNumber = 7
  uniformSize = "M"; emergencyContactName = "María Smoke"; emergencyContactPhone = "6000-0000"; teamId = $team1.Json.id
} $a.AdminToken $a.Id
Check "crear jugadora = 201 y PendingConsent" ($player.Status -eq 201 -and $player.Json.status -eq "PendingConsent") "status=$($player.Status)"
$playerId = $player.Json.id

# 4) Invitación y aceptación del acudiente
$guardianEmail = "acudiente-$ts@voleyapp.local"
$guardianInv = CallApi "POST" "/api/v1/invitations" @{ email = $guardianEmail; role = "Guardian"; playerId = $playerId; relationship = "Madre" } $a.AdminToken $a.Id
Check "invitar acudiente = 201" ($guardianInv.Status -eq 201) "status=$($guardianInv.Status)"
$guardianAccept = CallApi "POST" "/api/v1/invitations/accept" @{ token = $guardianInv.Json.token; fullName = "María Smoke"; password = $userPassword; deviceId = $device }
Check "aceptar invitación acudiente = 200" ($guardianAccept.Status -eq 200) "status=$($guardianAccept.Status)"
$guardianToken = $guardianAccept.Json.accessToken
Check "membresía de acudiente tiene rol Guardian" (($guardianAccept.Json.memberships[0].roles -contains "Guardian"))

# Invitar a la jugadora antes del consentimiento debe fallar
$playerInvEarly = CallApi "POST" "/api/v1/invitations" @{ email = "jugadora-$ts@voleyapp.local"; role = "Player"; playerId = $playerId } $a.AdminToken $a.Id
Check "no invitar cuenta de jugadora sin consentimiento = 409" ($playerInvEarly.Status -eq 409) "status=$($playerInvEarly.Status)"

# 5) Acudiente: ficha (con datos médicos si existen, sin ellos aún) y consentimiento
$gView = CallApi "GET" "/api/v1/players/$playerId" $null $guardianToken $a.Id
Check "acudiente ve la ficha = 200" ($gView.Status -eq 200) "status=$($gView.Status)"

$gConsent = CallApi "POST" "/api/v1/players/$playerId/consents" @{ type = "DataProcessing"; policyVersion = "v1"; textHash = "sha256:smoke-prueba"; evidenceJson = "{}" } $guardianToken $a.Id
Check "acudiente registra consentimiento y activa = 201 Active" ($gConsent.Status -eq 201 -and $gConsent.Json.playerStatus -eq "Active") "status=$($gConsent.Status) body=$($gConsent.Json | ConvertTo-Json -Compress)"

$dupConsent = CallApi "POST" "/api/v1/players/$playerId/consents" @{ type = "DataProcessing"; policyVersion = "v1"; textHash = "sha256:smoke-prueba" } $guardianToken $a.Id
Check "consentimiento duplicado activo = 409" ($dupConsent.Status -eq 409) "status=$($dupConsent.Status)"

$adminConsent = CallApi "POST" "/api/v1/players/$playerId/consents" @{ type = "PhotoPublication"; policyVersion = "v1"; textHash = "sha256:foto" } $a.AdminToken $a.Id
Check "admin no puede registrar consentimientos = 403" ($adminConsent.Status -eq 403) "status=$($adminConsent.Status)"

# 6) Invitar y aceptar a la jugadora (ya activa)
$playerEmail = "jugadora-$ts@voleyapp.local"
$pInv = CallApi "POST" "/api/v1/invitations" @{ email = $playerEmail; role = "Player"; playerId = $playerId } $a.AdminToken $a.Id
Check "invitar cuenta de jugadora activa = 201" ($pInv.Status -eq 201) "status=$($pInv.Status)"
$pAccept = CallApi "POST" "/api/v1/invitations/accept" @{ token = $pInv.Json.token; fullName = "Ana Smoke"; password = $userPassword; deviceId = $device }
Check "aceptar invitación de jugadora = 200" ($pAccept.Status -eq 200) "status=$($pAccept.Status)"
$playerToken = $pAccept.Json.accessToken
Check "membresía de jugadora tiene rol Player" (($pAccept.Json.memberships[0].roles -contains "Player"))

# 7) Datos médicos restringidos
$medPut = CallApi "PUT" "/api/v1/players/$playerId/medical" @{ allergies = "Polen"; injuries = "Esguince leve 2025" } $a.AdminToken $a.Id
Check "admin registra datos médicos = 204" ($medPut.Status -eq 204) "status=$($medPut.Status)"

$pSelf = CallApi "GET" "/api/v1/players/$playerId" $null $playerToken $a.Id
Check "jugadora ve su ficha = 200 pero SIN datos médicos" ($pSelf.Status -eq 200 -and $null -eq $pSelf.Json.medical) "status=$($pSelf.Status)"

$gView2 = CallApi "GET" "/api/v1/players/$playerId" $null $guardianToken $a.Id
Check "acudiente ve los datos médicos" ($gView2.Status -eq 200 -and $gView2.Json.medical -and $gView2.Json.medical.allergies -eq "Polen")

$pMedPut = CallApi "PUT" "/api/v1/players/$playerId/medical" @{ allergies = "X" } $playerToken $a.Id
Check "jugadora no puede editar datos médicos = 403" ($pMedPut.Status -eq 403) "status=$($pMedPut.Status)"

# 8) Entrenador invitado a un equipo: alcance limitado
$coachEmail = "entrenador-$ts@voleyapp.local"
$cInv = CallApi "POST" "/api/v1/invitations" @{ email = $coachEmail; role = "Coach"; teamId = $team1.Json.id } $a.AdminToken $a.Id
$cAccept = CallApi "POST" "/api/v1/invitations/accept" @{ token = $cInv.Json.token; fullName = "Coach Smoke"; password = $userPassword; deviceId = $device }
Check "aceptar invitación de entrenador = 200" ($cAccept.Status -eq 200) "status=$($cAccept.Status)"
$coachToken = $cAccept.Json.accessToken

$cPlayer = CallApi "GET" "/api/v1/players/$playerId" $null $coachToken $a.Id
Check "entrenador asignado ve ficha y datos médicos = 200" ($cPlayer.Status -eq 200 -and $cPlayer.Json.medical -and $cPlayer.Json.medical.allergies -eq "Polen") "status=$($cPlayer.Status)"
$cTeam = CallApi "POST" "/api/v1/categories" @{ name = "No permitido"; sortOrder = 9 } $coachToken $a.Id
Check "entrenador no gestiona categorías = 403" ($cTeam.Status -eq 403) "status=$($cTeam.Status)"

# 9) Aislamiento entre academias: datos de B con token de A
$bCat = CallApi "POST" "/api/v1/categories" @{ name = "Sub-13"; sortOrder = 1 } $b.AdminToken $b.Id
$bTeam = CallApi "POST" "/api/v1/teams" @{ categoryId = $bCat.Json.id; name = "Bravos"; seasonLabel = "2027" } $b.AdminToken $b.Id
$bPlayer = CallApi "POST" "/api/v1/players" @{ fullName = "Jugadora B"; birthDate = "2013-02-02"; teamId = $bTeam.Json.id } $b.AdminToken $b.Id
Check "crear jugadora en academia B = 201" ($bPlayer.Status -eq 201) "status=$($bPlayer.Status)"
$cross = CallApi "GET" "/api/v1/players/$($bPlayer.Json.id)" $null $a.AdminToken $a.Id
Check "admin A no ve jugadora de B (404) con su academia = 404" ($cross.Status -eq 404) "status=$($cross.Status)"
$cross2 = CallApi "GET" "/api/v1/players/$($bPlayer.Json.id)" $null $a.AdminToken $b.Id
Check "admin A no accede a academia B = 403" ($cross2.Status -eq 403) "status=$($cross2.Status)"
$cross3 = CallApi "GET" "/api/v1/players" $null $guardianToken $a.Id
Check "acudiente solo ve su propia hija (1 jugadora)" ($cross3.Status -eq 200 -and @($cross3.Json).Count -eq 1) "count=$(@($cross3.Json).Count)"

# 10) Cambio de equipo conserva historial
$move = CallApi "POST" "/api/v1/players/$playerId/team" @{ teamId = $team2.Json.id } $a.AdminToken $a.Id
Check "cambio de equipo = 204" ($move.Status -eq 204) "status=$($move.Status)"
$afterMove = CallApi "GET" "/api/v1/players/$playerId" $null $a.AdminToken $a.Id
Check "ficha muestra el nuevo equipo" ($afterMove.Json.teamId -eq $team2.Json.id)
$oldCoach = CallApi "GET" "/api/v1/players/$playerId" $null $coachToken $a.Id
Check "entrenador del equipo anterior ya no ve a la jugadora = 404" ($oldCoach.Status -eq 404) "status=$($oldCoach.Status)"

# 11) Solicitudes de datos del acudiente
$dsr = CallApi "POST" "/api/v1/players/$playerId/data-requests" @{ type = "Access"; description = "Quiero copia de los datos de mi hija" } $guardianToken $a.Id
Check "acudiente crea solicitud de datos = 201" ($dsr.Status -eq 201) "status=$($dsr.Status)"
$dsrList = CallApi "GET" "/api/v1/data-requests" $null $a.AdminToken $a.Id
Check "admin lista solicitudes = 200" ($dsrList.Status -eq 200 -and @($dsrList.Json).Count -ge 1)
$dsrResolve = CallApi "POST" "/api/v1/data-requests/$($dsr.Json.id)/resolve" @{ status = "Resolved"; resolutionNotes = "Entregado reporte" } $a.AdminToken $a.Id
Check "admin resuelve solicitud = 200" ($dsrResolve.Status -eq 200 -and $dsrResolve.Json.status -eq "Resolved") "status=$($dsrResolve.Status)"

# 12) Auditoría
$audit = CallApi "GET" "/api/v1/audit?limit=200" $null $a.AdminToken $a.Id
$actions = @()
if ($audit.Status -eq 200) { $actions = @($audit.Json | ForEach-Object { $_.action }) }
Check "auditoría registra consentimiento, activación, invitación y cambios" (($actions -contains "consent.granted") -and ($actions -contains "player.activated") -and ($actions -contains "invitation.accepted") -and ($actions -contains "player.team_changed")) "acciones=$($actions -join ',')"
$auditCoach = CallApi "GET" "/api/v1/audit" $null $coachToken $a.Id
Check "entrenador no lee auditoría = 403" ($auditCoach.Status -eq 403) "status=$($auditCoach.Status)"

# 13) Refresh token: rotación y detección de reuso (con la sesión de la jugadora)
$playerRefresh = $pAccept.Json.refreshToken
$r1 = CallApi "POST" "/api/v1/auth/refresh" @{ refreshToken = $playerRefresh }
Check "refresh rota el token = 200" ($r1.Status -eq 200 -and $r1.Json.refreshToken -ne $playerRefresh) "status=$($r1.Status)"
$reuseRefresh = CallApi "POST" "/api/v1/auth/refresh" @{ refreshToken = $playerRefresh }
Check "reuso de refresh revocado = 401" ($reuseRefresh.Status -eq 401) "status=$($reuseRefresh.Status)"
$afterReuse = CallApi "POST" "/api/v1/auth/refresh" @{ refreshToken = $r1.Json.refreshToken }
Check "tras reuso se revoca toda la familia = 401" ($afterReuse.Status -eq 401) "status=$($afterReuse.Status)"

# 14) Salud
$ready = CallApi "GET" "/health/ready"
Check "health/ready = 200 healthy" ($ready.Status -eq 200 -and $ready.Json.status -eq "healthy") "status=$($ready.Status)"

Write-Output ""
if ($script:failures -eq 0) {
  Write-Output "SMOKE_PHASE1_OK (academia A=$($a.Id), academia B=$($b.Id))"
  exit 0
} else {
  Write-Output "SMOKE_PHASE1_FAILED failures=$($script:failures)"
  exit 1
}
