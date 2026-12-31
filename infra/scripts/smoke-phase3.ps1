# smoke-phase3.ps1
# Prueba de humo end-to-end de la Fase 3 (Progreso) contra un API desplegado:
#   metas de jugadora con avance automático (lograda, sin datos, vencida, cancelada),
#   insignias automáticas (racha) y manuales, actitud, jugadora de la semana
#   (sugerencias, selección única, visibilidad en el equipo, historial) y notificaciones.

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

function Check {
  param([string]$Name, [bool]$Condition, [string]$Detail = "")
  if ($Condition) { Write-Output "OK    $Name" }
  else { $script:failures++; Write-Output "FAIL  $Name $Detail" }
}

function New-Mutation {
  param([string]$Entity, [string]$EntityId, [string]$Op, $BaseVersion = $null, $Payload = $null)
  return @{
    mutationId = [guid]::NewGuid().ToString()
    entity = $Entity
    entityId = $EntityId
    op = $Op
    baseVersion = $BaseVersion
    payload = $Payload
    clientRecordedAt = (Get-Date).ToUniversalTime().ToString("o")
  }
}

function Close-Number {
  param($Actual, [double]$Expected, [double]$Tolerance = 0.01)
  if ($null -eq $Actual) { return $false }
  return ([Math]::Abs([double]$Actual - $Expected) -le $Tolerance)
}

$ts = Get-Date -Format "HHmmss"
$userPassword = "Smoke-" + [Guid]::NewGuid().ToString("N").Substring(0, 14)
$device = "smoke3-" + $ts

# ---------------------------------------------------------------- setup
$login = CallApi "POST" "/api/v1/auth/login" @{ email = $PlatformAdminEmail; password = $PlatformAdminPassword; deviceId = $device }
Check "login plataforma 200" ($login.Status -eq 200) "status=$($login.Status)"
$pt = $login.Json.accessToken

$aca = CallApi "POST" "/api/v1/platform/academies" @{ name = "Academia F3 $ts"; slug = "f3-$ts"; adminEmail = "admin-f3-$ts@voleyapp.local" } $pt
$academyId = $aca.Json.id
$adminAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $aca.Json.adminInvitation.token; fullName = "Admin F3"; password = $userPassword; deviceId = $device }
Check "academia F3 y admin listos" ($aca.Status -eq 201 -and $adminAcc.Status -eq 200)
$admin = $adminAcc.Json.accessToken

$cat = CallApi "POST" "/api/v1/categories" @{ name = "Sub-15"; sortOrder = 1 } $admin $academyId
$team = CallApi "POST" "/api/v1/teams" @{ categoryId = $cat.Json.id; name = "Halcones"; seasonLabel = "2027" } $admin $academyId
$teamId = $team.Json.id
$p1 = CallApi "POST" "/api/v1/players" @{ fullName = "Ana F3"; birthDate = "2012-06-06"; jerseyNumber = 7; teamId = $teamId } $admin $academyId
$p2 = CallApi "POST" "/api/v1/players" @{ fullName = "Bea F3"; birthDate = "2012-07-07"; jerseyNumber = 9; teamId = $teamId } $admin $academyId
Check "equipo y dos jugadoras creados" ($team.Status -eq 201 -and $p1.Status -eq 201 -and $p2.Status -eq 201)
$p1Id = $p1.Json.id
$p2Id = $p2.Json.id

$cInv = CallApi "POST" "/api/v1/invitations" @{ email = "coach-f3-$ts@voleyapp.local"; role = "Coach"; teamId = $teamId } $admin $academyId
$cAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $cInv.Json.token; fullName = "Coach F3"; password = $userPassword; deviceId = $device }
$coach = $cAcc.Json.accessToken
Check "entrenador aceptado" ($cAcc.Status -eq 200)

function New-GuardianAndConsent {
  param([string]$PlayerId, [string]$Suffix)
  $inv = CallApi "POST" "/api/v1/invitations" @{ email = "acudiente-$Suffix-$ts@voleyapp.local"; role = "Guardian"; playerId = $PlayerId; relationship = "Madre" } $admin $academyId
  $acc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $inv.Json.token; fullName = "Acudiente $Suffix"; password = $userPassword; deviceId = $device }
  $consent = CallApi "POST" "/api/v1/players/$PlayerId/consents" @{ type = "DataProcessing"; policyVersion = "v1"; textHash = "sha256:smoke3" } $acc.Json.accessToken $academyId
  return $acc.Json.accessToken
}
$guardian = New-GuardianAndConsent $p1Id "1"
$guardian2 = New-GuardianAndConsent $p2Id "2"
Check "acudientes y consentimientos listos" ($guardian -and $guardian2)

# cuenta de la jugadora P1 (para notificaciones propias)
$pInv = CallApi "POST" "/api/v1/invitations" @{ email = "jugadora-f3-$ts@voleyapp.local"; role = "Player"; playerId = $p1Id } $admin $academyId
$pAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $pInv.Json.token; fullName = "Ana F3"; password = $userPassword; deviceId = $device }
Check "cuenta de jugadora P1 aceptada" ($pAcc.Status -eq 200)
$playerToken = $pAcc.Json.accessToken

# ---------------------------------------------------------------- sesión con acciones
$sess = CallApi "POST" "/api/v1/sessions" @{ teamId = $teamId; sessionType = "PracticeFree" } $coach $academyId
Check "sesión creada con 2 convocadas" ($sess.Status -eq 201 -and $sess.Json.playersCalledUp -eq 2) "status=$($sess.Status)"
$sessionId = $sess.Json.id

$mutations = @()
$mutations += New-Mutation "attendance" ([guid]::NewGuid().ToString()) "upsert" $null @{ sessionId = $sessionId; playerId = $p1Id; status = "Present" }
$mutations += New-Mutation "attendance" ([guid]::NewGuid().ToString()) "upsert" $null @{ sessionId = $sessionId; playerId = $p2Id; status = "Present" }
for ($i = 0; $i -lt 10; $i++) {
  $mutations += New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Serve"; rating = 3 }
}
foreach ($r in 3, 2, 2) { $mutations += New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Reception"; rating = $r } }
foreach ($r in 2, 0) { $mutations += New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Attack"; rating = $r } }
foreach ($r in 1, 1, 1) { $mutations += New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p2Id; fundamental = "Reception"; rating = $r } }

$push = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = $mutations } $coach $academyId
Check "acciones de la sesión aplicadas (20 mutaciones)" ($push.Status -eq 200 -and $push.Json.applied -eq 20) "applied=$($push.Json.applied) rejected=$($push.Json.rejected)"

# actitud (1–5)
$att1 = CallApi "PUT" "/api/v1/sessions/$sessionId/attitude/$p1Id" @{ score = 5; note = "Liderazgo y apoyo al equipo" } $coach $academyId
$att2 = CallApi "PUT" "/api/v1/sessions/$sessionId/attitude/$p2Id" @{ score = 3 } $coach $academyId
$attBad = CallApi "PUT" "/api/v1/sessions/$sessionId/attitude/$p2Id" @{ score = 6 } $coach $academyId
Check "actitud registrada (P1=5, P2=3) y fuera de rango = 400" ($att1.Status -eq 200 -and $att2.Status -eq 200 -and $attBad.Status -eq 400) "s=$($att1.Status),$($att2.Status),$($attBad.Status)"
$attList = CallApi "GET" "/api/v1/sessions/$sessionId/attitude" $null $coach $academyId
Check "listado de actitud = 2" ($attList.Status -eq 200 -and @($attList.Json).Count -eq 2)

# ---------------------------------------------------------------- metas de jugadora
$future = [DateTime]::UtcNow.AddDays(30).ToString("yyyy-MM-dd")
$pastStart = [DateTime]::UtcNow.AddDays(-20).ToString("yyyy-MM-dd")
$pastEnd = [DateTime]::UtcNow.AddDays(-5).ToString("yyyy-MM-dd")

# 1) baseline automático (recepción P1 = (3+2+2)/3 = 2.3333), objetivo 3.0 → 0 %
$g1 = CallApi "POST" "/api/v1/players/$p1Id/goals" @{ metricCode = "reception_avg"; targetValue = 3.0; dueDate = $future; notes = "Subir promedio de recepción" } $coach $academyId
Check "meta con valor inicial automático = 2.3333 y avance 0 %" ($g1.Status -eq 201 -and (Close-Number $g1.Json.baselineValue 2.3333 0.001) -and (Close-Number $g1.Json.currentValue 2.3333 0.001) -and (Close-Number $g1.Json.progressPercent 0) -and $g1.Json.hasData) "status=$($g1.Status) base=$($g1.Json.baselineValue) cur=$($g1.Json.currentValue) pct=$($g1.Json.progressPercent)"

# 2) meta ya lograda: base 1.0 → 2.0, actual 2.3333
$g2 = CallApi "POST" "/api/v1/players/$p1Id/goals" @{ metricCode = "reception_avg"; baselineValue = 1.0; targetValue = 2.0; dueDate = $future } $coach $academyId
Check "meta lograda: achieved=true, avance 100 %" ($g2.Status -eq 201 -and $g2.Json.achieved -eq $true -and $g2.Json.effectiveStatus -eq "Achieved" -and (Close-Number $g2.Json.progressPercent 100)) "status=$($g2.Status) eff=$($g2.Json.effectiveStatus) pct=$($g2.Json.progressPercent)"

# 3) meta sin datos (P2 no tiene ataques)
$g3 = CallApi "POST" "/api/v1/players/$p2Id/goals" @{ metricCode = "attack_efficiency"; baselineValue = 0.2; targetValue = 0.5; dueDate = $future } $coach $academyId
Check "meta sin datos: currentValue null, avance null (no 0), hasData=false" ($g3.Status -eq 201 -and $null -eq $g3.Json.currentValue -and $null -eq $g3.Json.progressPercent -and $g3.Json.hasData -eq $false -and $g3.Json.effectiveStatus -eq "Active") "status=$($g3.Status) cur=$($g3.Json.currentValue) pct=$($g3.Json.progressPercent) hasData=$($g3.Json.hasData)"

# 4) meta vencida sin lograrse
$g4 = CallApi "POST" "/api/v1/players/$p1Id/goals" @{ metricCode = "reception_avg"; baselineValue = 2.0; targetValue = 2.5; startDate = $pastStart; dueDate = $pastEnd } $coach $academyId
Check "meta vencida sin lograrse: effectiveStatus=Missed" ($g4.Status -eq 201 -and $g4.Json.effectiveStatus -eq "Missed" -and $g4.Json.achieved -eq $false) "status=$($g4.Status) eff=$($g4.Json.effectiveStatus)"

# actualizar objetivo de la meta 1 a 3.2 y recalcular avance: (2.3333-2.3333)/(3.2-2.3333) = 0
$g1Upd = CallApi "PATCH" "/api/v1/players/$p1Id/goals/$($g1.Json.id)" @{ targetValue = 3.2; dueDate = $future; notes = "Ajuste" } $coach $academyId
Check "actualizar meta = 200 con nuevo objetivo 3.2" ($g1Upd.Status -eq 200 -and (Close-Number $g1Upd.Json.targetValue 3.2)) "status=$($g1Upd.Status)"
$g4Cancel = CallApi "POST" "/api/v1/players/$p1Id/goals/$($g4.Json.id)/cancel" $null $coach $academyId
Check "cancelar meta = 200 Cancelled" ($g4Cancel.Status -eq 200 -and $g4Cancel.Json.status -eq "Cancelled") "status=$($g4Cancel.Status)"

$goalsList = CallApi "GET" "/api/v1/players/$p1Id/goals" $null $guardian $academyId
Check "acudiente ve las metas vigentes de su hija (2: activa y lograda)" ($goalsList.Status -eq 200 -and @($goalsList.Json).Count -eq 2) "status=$($goalsList.Status) count=$(@($goalsList.Json).Count)"

$gBad = CallApi "POST" "/api/v1/players/$p1Id/goals" @{ metricCode = "inventado"; baselineValue = 1; targetValue = 2; dueDate = $future } $coach $academyId
Check "indicador inválido = 400" ($gBad.Status -eq 400) "status=$($gBad.Status)"
$gGuardian = CallApi "POST" "/api/v1/players/$p1Id/goals" @{ metricCode = "reception_avg"; baselineValue = 1; targetValue = 2; dueDate = $future } $guardian $academyId
Check "acudiente no crea metas = 403" ($gGuardian.Status -eq 403) "status=$($gGuardian.Status)"
$gNoData = CallApi "POST" "/api/v1/players/$p2Id/goals" @{ metricCode = "serve_quality"; targetValue = 3.0; dueDate = $future } $coach $academyId
Check "crear meta sin datos y sin baseline manual = 400" ($gNoData.Status -eq 400) "status=$($gNoData.Status)"

# ---------------------------------------------------------------- evaluación: metas logradas + insignias automáticas
$eval1 = CallApi "POST" "/api/v1/badges/evaluate" $null $coach $academyId
$badgeAwarded = @($eval1.Json.badges | Where-Object { $_.playerId -eq $p1Id })
Check "evaluar: 1 meta lograda (g2) y >= 1 insignia automática (racha 10 saques)" ($eval1.Status -eq 200 -and $eval1.Json.goalsAchieved -ge 1 -and $eval1.Json.badgesAwarded -ge 1 -and $badgeAwarded.Count -ge 1) "status=$($eval1.Status) goals=$($eval1.Json.goalsAchieved) badges=$($eval1.Json.badgesAwarded)"

$eval2 = CallApi "POST" "/api/v1/badges/evaluate" $null $coach $academyId
Check "evaluar de nuevo es idempotente: 0 metas nuevas y 0 insignias nuevas" ($eval2.Status -eq 200 -and $eval2.Json.goalsAchieved -eq 0 -and $eval2.Json.badgesAwarded -eq 0) "goals=$($eval2.Json.goalsAchieved) badges=$($eval2.Json.badgesAwarded)"

$p1Badges = CallApi "GET" "/api/v1/players/$p1Id/badges" $null $guardian $academyId
$streak = @($p1Badges.Json | Where-Object { $_.code -eq "streak_10_serves_no_error" })
Check "P1 tiene la insignia 'streak_10_serves_no_error' con evidencia" ($p1Badges.Status -eq 200 -and $streak.Count -eq 1 -and $streak[0].evidenceJson -and $streak[0].awardedManually -eq $false) "count=$(@($p1Badges.Json).Count)"
$p2Badges = CallApi "GET" "/api/v1/players/$p2Id/badges" $null $guardian2 $academyId
Check "P2 no tiene insignias automáticas (todavía)" ($p2Badges.Status -eq 200 -and @($p2Badges.Json).Count -eq 0) "count=$(@($p2Badges.Json).Count)"

# catálogo de insignias: 3 del sistema visibles
$defs = CallApi "GET" "/api/v1/badges" $null $guardian $academyId
Check "catálogo con las 3 insignias del sistema visibles para el acudiente" ($defs.Status -eq 200 -and @($defs.Json | Where-Object { $_.isSystem -eq $true }).Count -ge 3) "count=$(@($defs.Json).Count)"

# insignia manual creada por el admin y otorgada por el entrenador
$manualDef = CallApi "POST" "/api/v1/badges" @{ code = "fair_play"; name = "Juego limpio"; description = "Compañerismo y respeto dentro y fuera de la cancha"; icon = "handshake"; ruleType = "Manual"; ruleJson = "{}" } $admin $academyId
Check "crear insignia manual = 201" ($manualDef.Status -eq 201) "status=$($manualDef.Status)"
$dupDef = CallApi "POST" "/api/v1/badges" @{ code = "fair_play"; name = "Otra"; description = "x"; icon = "x"; ruleType = "Manual"; ruleJson = "{}" } $admin $academyId
Check "código de insignia duplicado = 409" ($dupDef.Status -eq 409) "status=$($dupDef.Status)"
$award1 = CallApi "POST" "/api/v1/badges/$($manualDef.Json.id)/award" @{ playerId = $p2Id; reason = "Excelente compañerismo con sus compañeras" } $coach $academyId
Check "entrenador otorga insignia manual a P2 = 201" ($award1.Status -eq 201 -and $award1.Json.awardedManually -eq $true) "status=$($award1.Status)"
$award2 = CallApi "POST" "/api/v1/badges/$($manualDef.Json.id)/award" @{ playerId = $p2Id; reason = "Otra vez" } $coach $academyId
Check "otorgar dos veces la misma insignia = 409" ($award2.Status -eq 409) "status=$($award2.Status)"
$awardAuto = CallApi "POST" "/api/v1/badges/$($badgeAwarded[0].badgeDefinitionId)/award" @{ playerId = $p2Id; reason = "x" } $coach $academyId
Check "no se puede otorgar a mano una insignia automática = 400" ($awardAuto.Status -eq 400) "status=$($awardAuto.Status)"
$awardGuardian = CallApi "POST" "/api/v1/badges/$($manualDef.Json.id)/award" @{ playerId = $p1Id; reason = "x" } $guardian $academyId
Check "acudiente no otorga insignias = 403" ($awardGuardian.Status -eq 403) "status=$($awardGuardian.Status)"
$p2Badges2 = CallApi "GET" "/api/v1/players/$p2Id/badges" $null $guardian2 $academyId
Check "P2 ahora tiene la insignia manual (1)" ($p2Badges2.Status -eq 200 -and @($p2Badges2.Json).Count -eq 1 -and $p2Badges2.Json[0].code -eq "fair_play") "count=$(@($p2Badges2.Json).Count)"
$evalGuardian = CallApi "POST" "/api/v1/badges/evaluate" $null $guardian $academyId
Check "acudiente no puede evaluar metas/insignias = 403" ($evalGuardian.Status -eq 403) "status=$($evalGuardian.Status)"
$evalPlayer = CallApi "POST" "/api/v1/badges/evaluate" $null $playerToken $academyId
Check "jugadora no puede evaluar metas/insignias = 403" ($evalPlayer.Status -eq 403) "status=$($evalPlayer.Status)"

# ---------------------------------------------------------------- notificaciones
$gNotifs = CallApi "GET" "/api/v1/notifications" $null $guardian $academyId
$gTypes = @($gNotifs.Json | ForEach-Object { $_.type })
Check "acudiente de P1 recibió notificaciones de meta lograda e insignia" ($gNotifs.Status -eq 200 -and ($gTypes -contains "goal_achieved") -and ($gTypes -contains "badge_awarded")) "types=$($gTypes -join ',')"
$pNotifs = CallApi "GET" "/api/v1/notifications?unreadOnly=true" $null $playerToken $academyId
$pTypes = @($pNotifs.Json | ForEach-Object { $_.type })
Check "jugadora P1 recibió notificación de insignia" ($pNotifs.Status -eq 200 -and ($pTypes -contains "badge_awarded")) "types=$($pTypes -join ',')"
$g2Notifs = CallApi "GET" "/api/v1/notifications" $null $guardian2 $academyId
$g2Types = @($g2Notifs.Json | ForEach-Object { $_.type })
Check "acudiente de P2 recibió notificación de insignia manual" ($g2Notifs.Status -eq 200 -and ($g2Types -contains "badge_awarded")) "types=$($g2Types -join ',')"

if (@($pNotifs.Json).Count -gt 0) {
  $firstId = $pNotifs.Json[0].id
  $read = CallApi "POST" "/api/v1/notifications/$firstId/read" $null $playerToken $academyId
  Check "marcar notificación como leída = 200 con readAt" ($read.Status -eq 200 -and $read.Json.readAt) "status=$($read.Status)"
  $pUnread = CallApi "GET" "/api/v1/notifications?unreadOnly=true" $null $playerToken $academyId
  Check "la notificación leída sale de las no leídas" ($pUnread.Status -eq 200 -and @($pUnread.Json).Count -eq (@($pNotifs.Json).Count - 1)) "unread=$(@($pUnread.Json).Count)"
} else {
  Check "marcar notificación como leída = 200 con readAt" $false "no había notificaciones para la jugadora"
  Check "la notificación leída sale de las no leídas" $false "no había notificaciones para la jugadora"
}

# ---------------------------------------------------------------- jugadora de la semana
$today = [DateTime]::UtcNow.Date
$monday = $today.AddDays(-(([int]$today.DayOfWeek + 6) % 7))
$week = $monday.ToString("yyyy-MM-dd")

$suggestions = CallApi "GET" "/api/v1/teams/$teamId/player-of-week/suggestions?weekStart=$week" $null $coach $academyId
$sug = @($suggestions.Json.suggestions)
Check "sugerencias = 200 con 2 candidatas ordenadas por puntaje" ($suggestions.Status -eq 200 -and $sug.Count -eq 2 -and $sug[0].score -ge $sug[1].score) "status=$($suggestions.Status) count=$($sug.Count)"
Check "la primera sugerida es P1 (mejor actitud 5/5 y asistencia 100 %)" ($sug.Count -eq 2 -and $sug[0].playerId -eq $p1Id -and (Close-Number $sug[0].attendancePct 100) -and (Close-Number $sug[0].attitudeAvg 5)) "first=$($sug[0].playerId) att=$($sug[0].attendancePct) atti=$($sug[0].attitudeAvg)"
Check "cada sugerencia trae razón textual" ($sug.Count -eq 2 -and $sug[0].rationale -and $sug[1].rationale) "rationale=$($sug[0].rationale)"

$select = CallApi "POST" "/api/v1/teams/$teamId/player-of-week" @{ weekStart = $week; playerId = $p1Id; reason = "Mejor actitud y saque consistente durante la semana" } $coach $academyId
Check "elegir jugadora de la semana = 201" ($select.Status -eq 201 -and $select.Json.playerId -eq $p1Id -and $select.Json.weekStart -eq $week) "status=$($select.Status) body=$($select.Json | ConvertTo-Json -Compress)"
$selectDup = CallApi "POST" "/api/v1/teams/$teamId/player-of-week" @{ weekStart = $week; playerId = $p2Id; reason = "Otra" } $coach $academyId
Check "segunda jugadora de la semana en el mismo equipo y semana = 409" ($selectDup.Status -eq 409) "status=$($selectDup.Status)"
$selectGuardian = CallApi "POST" "/api/v1/teams/$teamId/player-of-week" @{ weekStart = $week; playerId = $p2Id; reason = "x" } $guardian $academyId
Check "acudiente no elige jugadora de la semana = 403" ($selectGuardian.Status -eq 403) "status=$($selectGuardian.Status)"

$potwList = CallApi "GET" "/api/v1/teams/$teamId/player-of-week" $null $guardian $academyId
Check "el acudiente del equipo ve la publicación (1, con nombre y razón)" ($potwList.Status -eq 200 -and @($potwList.Json).Count -eq 1 -and $potwList.Json[0].playerName -eq "Ana F3" -and $potwList.Json[0].reason) "status=$($potwList.Status) count=$(@($potwList.Json).Count)"
$history = CallApi "GET" "/api/v1/teams/$teamId/player-of-week/history" $null $coach $academyId
$h1 = @($history.Json | Where-Object { $_.playerId -eq $p1Id })[0]
Check "historial: P1 elegida 1 vez en la semana" ($history.Status -eq 200 -and $h1.timesSelected -eq 1 -and $h1.lastWeekStart -eq $week) "status=$($history.Status)"
$gNotifsAfter = CallApi "GET" "/api/v1/notifications" $null $guardian $academyId
$gTypesAfter = @($gNotifsAfter.Json | ForEach-Object { $_.type })
Check "el equipo recibió notificación de jugadora de la semana" ($gTypesAfter -contains "player_of_week") "types=$($gTypesAfter -join ',')"

# aislamiento: una academia no ve la jugadora de la semana de otra
$acaB = CallApi "POST" "/api/v1/platform/academies" @{ name = "Academia F3B $ts"; slug = "f3b-$ts"; adminEmail = "admin-f3b-$ts@voleyapp.local" } $pt
$accB = CallApi "POST" "/api/v1/invitations/accept" @{ token = $acaB.Json.adminInvitation.token; fullName = "Admin F3B"; password = $userPassword; deviceId = $device }
$otherList = CallApi "GET" "/api/v1/teams/$teamId/player-of-week" $null $accB.Json.accessToken $acaB.Json.id
Check "otra academia no ve la jugadora de la semana de este equipo = 404" ($otherList.Status -eq 404) "status=$($otherList.Status)"

$ready = CallApi "GET" "/health/ready"
Check "health/ready = 200 healthy" ($ready.Status -eq 200 -and $ready.Json.status -eq "healthy") "status=$($ready.Status)"

Write-Output ""
if ($script:failures -eq 0) {
  Write-Output "SMOKE_PHASE3_OK (academia=$academyId)"
  exit 0
} else {
  Write-Output "SMOKE_PHASE3_FAILED failures=$($script:failures)"
  exit 1
}
