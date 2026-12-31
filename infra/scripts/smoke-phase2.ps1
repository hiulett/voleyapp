# smoke-phase2.ps1
# Prueba de humo end-to-end de la Fase 2 (Cancha) contra un API desplegado:
#   calendario recurrente, sesiones, aviso de ausencia, sync offline (push/pull/bootstrap),
#   idempotencia, conflictos y resolución, acciones inmutables con anulación, indicadores,
#   RPE, pruebas físicas, partido, comentarios y permisos.
#
# Uso:
#   powershell -ExecutionPolicy Bypass -File infra\scripts\smoke-phase2.ps1 `
#     -PlatformAdminEmail admin@voleyapp.local -PlatformAdminPassword '<password>'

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
$device = "smoke2-" + $ts

# ---------------------------------------------------------------- setup
$login = CallApi "POST" "/api/v1/auth/login" @{ email = $PlatformAdminEmail; password = $PlatformAdminPassword; deviceId = $device }
Check "login plataforma 200" ($login.Status -eq 200) "status=$($login.Status)"
$pt = $login.Json.accessToken

$adminEmail = "admin-f2-$ts@voleyapp.local"
$aca = CallApi "POST" "/api/v1/platform/academies" @{ name = "Academia F2 $ts"; slug = "f2-$ts"; adminEmail = $adminEmail } $pt
Check "crear academia F2 = 201" ($aca.Status -eq 201) "status=$($aca.Status)"
$academyId = $aca.Json.id
$adminAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $aca.Json.adminInvitation.token; fullName = "Admin F2"; password = $userPassword; deviceId = $device }
Check "aceptar invitación admin F2 = 200" ($adminAcc.Status -eq 200) "status=$($adminAcc.Status)"
$admin = $adminAcc.Json.accessToken

$cat = CallApi "POST" "/api/v1/categories" @{ name = "Sub-17"; sortOrder = 1 } $admin $academyId
$team = CallApi "POST" "/api/v1/teams" @{ categoryId = $cat.Json.id; name = "Tigres"; seasonLabel = "2027" } $admin $academyId
Check "categoría y equipo creados" ($cat.Status -eq 201 -and $team.Status -eq 201)
$teamId = $team.Json.id

$p1 = CallApi "POST" "/api/v1/players" @{ fullName = "Ana F2"; birthDate = "2011-03-03"; jerseyNumber = 5; teamId = $teamId } $admin $academyId
$p2 = CallApi "POST" "/api/v1/players" @{ fullName = "Bea F2"; birthDate = "2011-04-04"; jerseyNumber = 6; teamId = $teamId } $admin $academyId
Check "dos jugadoras creadas = 201" ($p1.Status -eq 201 -and $p2.Status -eq 201)
$p1Id = $p1.Json.id
$p2Id = $p2.Json.id

# entrenador asignado al equipo
$coachEmail = "coach-f2-$ts@voleyapp.local"
$cInv = CallApi "POST" "/api/v1/invitations" @{ email = $coachEmail; role = "Coach"; teamId = $teamId } $admin $academyId
$cAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $cInv.Json.token; fullName = "Coach F2"; password = $userPassword; deviceId = $device }
Check "entrenador aceptado = 200" ($cAcc.Status -eq 200) "status=$($cAcc.Status)"
$coach = $cAcc.Json.accessToken

# acudientes + consentimiento (activa a las jugadoras)
function New-Guardian {
  param([string]$PlayerId, [string]$Suffix)
  $email = "acudiente-$Suffix-$ts@voleyapp.local"
  $inv = CallApi "POST" "/api/v1/invitations" @{ email = $email; role = "Guardian"; playerId = $PlayerId; relationship = "Madre" } $admin $academyId
  $acc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $inv.Json.token; fullName = "Acudiente $Suffix"; password = $userPassword; deviceId = $device }
  $consent = CallApi "POST" "/api/v1/players/$PlayerId/consents" @{ type = "DataProcessing"; policyVersion = "v1"; textHash = "sha256:smoke2" } $acc.Json.accessToken $academyId
  return [pscustomobject]@{ Token = $acc.Json.accessToken; Consent = $consent }
}
$g1 = New-Guardian $p1Id "1"
$g2 = New-Guardian $p2Id "2"
Check "consentimientos activan a ambas jugadoras" ($g1.Consent.Status -eq 201 -and $g1.Consent.Json.playerStatus -eq "Active" -and $g2.Consent.Json.playerStatus -eq "Active")
$guardian = $g1.Token

# ---------------------------------------------------------------- catálogo: retos y pruebas físicas
$chal = CallApi "POST" "/api/v1/challenge-definitions" @{ name = "10 saques a zona"; description = "Saques a zonas marcadas"; fundamental = "Serve"; attempts = 10; protocol = "10 saques consecutivos a zona 1 y 6"; unit = "saques" } $coach $academyId
Check "crear reto medible = 201" ($chal.Status -eq 201) "status=$($chal.Status)"
$pdef = CallApi "POST" "/api/v1/physical-test-definitions" @{ name = "Alcance de salto"; protocol = "Salto vertical con brazos desde posición de parado, 3 intentos, se registra el mejor"; unit = "cm"; frequencyMonths = 1 } $coach $academyId
Check "crear prueba física = 201" ($pdef.Status -eq 201) "status=$($pdef.Status)"
$pres = CallApi "POST" "/api/v1/players/$p1Id/physical-tests" @{ definitionId = $pdef.Json.id; value = 215.5; testedOn = "2026-12-30"; notes = "Primera medición" } $coach $academyId
Check "registrar resultado de prueba física = 201" ($pres.Status -eq 201 -and (Close-Number $pres.Json.value 215.5)) "status=$($pres.Status)"
$plist = CallApi "GET" "/api/v1/players/$p1Id/physical-tests" $null $guardian $academyId
Check "acudiente ve la prueba física de su hija (1)" ($plist.Status -eq 200 -and @($plist.Json).Count -eq 1) "status=$($plist.Status)"
$pdup = CallApi "POST" "/api/v1/players/$p1Id/physical-tests" @{ definitionId = $pdef.Json.id; value = 220; testedOn = "2026-12-30" } $coach $academyId
Check "resultado duplicado misma fecha = 409" ($pdup.Status -eq 409) "status=$($pdup.Status)"

# ---------------------------------------------------------------- calendario recurrente
$evt = CallApi "POST" "/api/v1/events" @{
  teamId = $teamId; type = "Practice"; title = "Práctica semanal"; location = "Cancha 1"
  startsAt = "2027-01-04T22:00:00Z"; endsAt = "2027-01-05T00:00:00Z"
  recurrenceType = "Weekly"; recurrenceDays = @(1, 3); recurrenceUntil = "2027-01-31"
} $coach $academyId
Check "crear evento semanal (lun/mié) = 201 con 8 ocurrencias" ($evt.Status -eq 201 -and $evt.Json.occurrenceCount -eq 8) "status=$($evt.Status) count=$($evt.Json.occurrenceCount)"

$cal = CallApi "GET" "/api/v1/calendar?from=2027-01-01T00:00:00Z&to=2027-02-01T00:00:00Z" $null $coach $academyId
$occs = @($cal.Json | Where-Object { $_.eventId -eq $evt.Json.id } | Sort-Object startsAt)
Check "calendario devuelve las 8 ocurrencias con título del evento" ($cal.Status -eq 200 -and $occs.Count -eq 8 -and $occs[0].title -eq "Práctica semanal") "count=$($occs.Count)"
$occ1 = $occs[0]
$occ2 = $occs[1]

# aviso de ausencia del acudiente para la segunda ocurrencia
$notice = CallApi "POST" "/api/v1/occurrences/$($occ2.id)/absence-notices" @{ playerId = $p1Id; reason = "Cita médica" } $guardian $academyId
Check "acudiente avisa ausencia = 201" ($notice.Status -eq 201) "status=$($notice.Status)"
$notices = CallApi "GET" "/api/v1/occurrences/$($occ2.id)/absence-notices" $null $coach $academyId
Check "entrenador ve 1 aviso de ausencia" ($notices.Status -eq 200 -and @($notices.Json).Count -eq 1) "count=$(@($notices.Json).Count)"

# reprogramar y cancelar la última ocurrencia
$resch = CallApi "POST" "/api/v1/occurrences/$($occs[7].id)/reschedule" @{ startsAt = "2027-02-01T22:00:00Z"; endsAt = "2027-02-02T00:00:00Z"; reason = "Cancha ocupada" } $coach $academyId
Check "reprogramar ocurrencia = 200 Changed" ($resch.Status -eq 200 -and $resch.Json.status -eq "Changed") "status=$($resch.Status)"
$canc = CallApi "POST" "/api/v1/occurrences/$($occs[6].id)/cancel" @{ reason = "Suspendida" } $coach $academyId
Check "cancelar ocurrencia = 200 Cancelled" ($canc.Status -eq 200 -and $canc.Json.status -eq "Cancelled") "status=$($canc.Status)"

# ---------------------------------------------------------------- sesión desde ocurrencia + ausencia prefijada
$sess = CallApi "POST" "/api/v1/sessions" @{ teamId = $teamId; occurrenceId = $occ1.id; sessionType = "PracticeFree" } $coach $academyId
Check "crear sesión desde ocurrencia = 201 con 2 convocadas" ($sess.Status -eq 201 -and $sess.Json.playersCalledUp -eq 2) "status=$($sess.Status) players=$($sess.Json.playersCalledUp)"
$sessionId = $sess.Json.id

$sess2 = CallApi "POST" "/api/v1/sessions" @{ teamId = $teamId; occurrenceId = $occ2.id; sessionType = "PracticeFree" } $coach $academyId
$sum2 = CallApi "GET" "/api/v1/sessions/$($sess2.Json.id)" $null $coach $academyId
$p1s2 = @($sum2.Json.players | Where-Object { $_.playerId -eq $p1Id })[0]
Check "aviso de ausencia prefija asistencia Excused (GuardianNotice)" ($sess2.Status -eq 201 -and $p1s2.attendanceStatus -eq "Excused" -and $p1s2.attendanceSource -eq "GuardianNotice") "status=$($p1s2.attendanceStatus)"

# ---------------------------------------------------------------- bootstrap / sync
$boot = CallApi "GET" "/api/v1/sync/bootstrap" $null $coach $academyId
Check "bootstrap = 200 con cursor, 2 jugadoras y sesiones abiertas" ($boot.Status -eq 200 -and $boot.Json.cursor -gt 0 -and @($boot.Json.data.players).Count -eq 2 -and @($boot.Json.data.sessions).Count -ge 2) "status=$($boot.Status) cursor=$($boot.Json.cursor)"
$cursor0 = $boot.Json.cursor

# lote 1: asistencia + acciones (saque, recepción, ataque, defensa) + esfuerzo
$attId = [guid]::NewGuid().ToString()
$serveZeroId = [guid]::NewGuid().ToString()
$serveTwoId = [guid]::NewGuid().ToString()
$batch = @()
$batch += New-Mutation "attendance" $attId "upsert" $null @{ sessionId = $sessionId; playerId = $p1Id; status = "Present" }
foreach ($r in 4, 2, 0, 4) {
  $id = if ($r -eq 0) { $serveZeroId } elseif ($r -eq 2) { $serveTwoId } else { [guid]::NewGuid().ToString() }
  $batch += New-Mutation "action_entry" $id "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Serve"; rating = $r; zone = "Zona 1" }
}
foreach ($r in 3, 2, 1) { $batch += New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Reception"; rating = $r } }
foreach ($r in 2, 2, 0, 1) { $batch += New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Attack"; rating = $r } }
foreach ($r in 1, 1, 0, 1) { $batch += New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Defense"; rating = $r } }
$batch += New-Mutation "effort" $sessionId "upsert" $null @{ sessionId = $sessionId; playerId = $p1Id; effort = 7 }
Check "lote construido con 17 mutaciones" ($batch.Count -eq 17) "count=$($batch.Count)"

$push1 = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = $batch } $coach $academyId
Check "push lote 1: 17 aplicadas, 0 rechazadas" ($push1.Status -eq 200 -and $push1.Json.applied -eq 17 -and $push1.Json.rejected -eq 0 -and $push1.Json.conflicts -eq 0) "status=$($push1.Status) applied=$($push1.Json.applied) rejected=$($push1.Json.rejected) conflicts=$($push1.Json.conflicts)"

$pushReplay = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = $batch } $coach $academyId
Check "reenvío del mismo lote: 17 duplicadas, 0 aplicadas" ($pushReplay.Status -eq 200 -and $pushReplay.Json.duplicates -eq 17 -and $pushReplay.Json.applied -eq 0) "applied=$($pushReplay.Json.applied) dup=$($pushReplay.Json.duplicates)"

$sum = CallApi "GET" "/api/v1/sessions/$sessionId" $null $coach $academyId
$p1s = @($sum.Json.players | Where-Object { $_.playerId -eq $p1Id })[0]
Check "resumen: P1 presente, esfuerzo 7, 15 acciones" ($p1s.attendanceStatus -eq "Present" -and $p1s.effort -eq 7 -and $p1s.actionsTotal -eq 15) "att=$($p1s.attendanceStatus) effort=$($p1s.effort) actions=$($p1s.actionsTotal)"
Check "resumen: indicador de saque = 2.5 con 4 intentos" ((Close-Number $p1s.indicators.serveQuality.value 2.5) -and $p1s.indicators.serveQuality.attempts -eq 4) "value=$($p1s.indicators.serveQuality.value)"

# ---------------------------------------------------------------- conflicto y resolución
$conflictPush = CallApi "POST" "/api/v1/sync/push" @{ deviceId = "otro-dispositivo"; mutations = @((New-Mutation "attendance" $attId "upsert" 0 @{ sessionId = $sessionId; playerId = $p1Id; status = "Absent" })) } $coach $academyId
$conflictId = $conflictPush.Json.results[0].conflictId
Check "versión obsoleta => conflict con conflictId" ($conflictPush.Status -eq 200 -and $conflictPush.Json.results[0].status -eq "conflict" -and $conflictId) "status=$($conflictPush.Json.results[0].status)"

$confList = CallApi "GET" "/api/v1/sync/conflicts" $null $coach $academyId
Check "listado de conflictos pendientes = 1" ($confList.Status -eq 200 -and @($confList.Json).Count -eq 1) "count=$(@($confList.Json).Count)"
$confSolve = CallApi "POST" "/api/v1/sync/conflicts/$conflictId/resolve" @{ resolution = "keep_client" } $coach $academyId
Check "resolver conflicto keep_client = 200" ($confSolve.Status -eq 200 -and $confSolve.Json.resolution -eq "keep_client") "status=$($confSolve.Status)"

$sumAfter = CallApi "GET" "/api/v1/sessions/$sessionId" $null $coach $academyId
$p1After = @($sumAfter.Json.players | Where-Object { $_.playerId -eq $p1Id })[0]
Check "tras keep_client la asistencia queda Absent" ($p1After.attendanceStatus -eq "Absent") "att=$($p1After.attendanceStatus)"

# nuevo push con la versión correcta (la fila quedó en versión 2 tras resolver)
$okPush = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @((New-Mutation "attendance" $attId "upsert" 2 @{ sessionId = $sessionId; playerId = $p1Id; status = "Late"; note = "Llegó 10 min tarde" })) } $coach $academyId
Check "push con versión vigente = applied" ($okPush.Status -eq 200 -and $okPush.Json.results[0].status -eq "applied" -and $okPush.Json.results[0].serverVersion -eq 3) "status=$($okPush.Json.results[0].status) v=$($okPush.Json.results[0].serverVersion)"

# segundo conflicto: se conserva la versión del servidor
$conflict2 = CallApi "POST" "/api/v1/sync/push" @{ deviceId = "otro-dispositivo"; mutations = @((New-Mutation "attendance" $attId "upsert" 1 @{ sessionId = $sessionId; playerId = $p1Id; status = "Present" })) } $coach $academyId
$conflict2Id = $conflict2.Json.results[0].conflictId
$solve2 = CallApi "POST" "/api/v1/sync/conflicts/$conflict2Id/resolve" @{ resolution = "keep_server" } $coach $academyId
$sumAfter2 = CallApi "GET" "/api/v1/sessions/$sessionId" $null $coach $academyId
$p1After2 = @($sumAfter2.Json.players | Where-Object { $_.playerId -eq $p1Id })[0]
Check "conflicto con keep_server conserva Late del servidor" ($conflict2.Json.results[0].status -eq "conflict" -and $solve2.Status -eq 200 -and $p1After2.attendanceStatus -eq "Late") "att=$($p1After2.attendanceStatus)"

# ---------------------------------------------------------------- anulación (void) de acción
$void = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @((New-Mutation "action_entry" $serveZeroId "void" $null @{ reason = "error de tipeo" })) } $coach $academyId
Check "anular acción (void) = applied" ($void.Status -eq 200 -and $void.Json.results[0].status -eq "applied") "status=$($void.Json.results[0].status)"
$voidReplay = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @((New-Mutation "action_entry" $serveZeroId "void" $null @{ reason = "otra vez" })) } $coach $academyId
Check "anular de nuevo la misma acción = duplicate" ($voidReplay.Json.results[0].status -eq "duplicate") "status=$($voidReplay.Json.results[0].status)"

# ---------------------------------------------------------------- indicadores (fórmulas §5.3)
$stats = CallApi "GET" "/api/v1/stats/players/$p1Id`?sessionType=practice&groupBy=week&from=2026-12-01T00:00:00Z&to=2027-03-01T00:00:00Z" $null $coach $academyId
$ind = $stats.Json.total.indicators
$serveOk = (Close-Number $ind.serveQuality.value 3.3333) -and $ind.serveQuality.attempts -eq 3
$acesOk = (Close-Number $ind.serveAcesPct.value 66.6667) -and (Close-Number $ind.serveErrorPct.value 0)
$recOk = (Close-Number $ind.receptionAverage.value 2) -and (Close-Number $ind.receptionPerfectPct.value 33.3333) -and $ind.receptionAverage.attempts -eq 3
$atkOk = (Close-Number $ind.attackEfficiency.value 0.25) -and $ind.attackEfficiency.attempts -eq 4
$defOk = (Close-Number $ind.defenseEffectiveness.value 75) -and $ind.defenseEffectiveness.attempts -eq 4
Check "indicadores: saque (calidad 3.33, aces 66.67, errores 0, n=3)" $serveOk "q=$($ind.serveQuality.value) aces=$($ind.serveAcesPct.value) err=$($ind.serveErrorPct.value)"
Check "indicadores: recepción (promedio 2, perfecta 33.33, n=3)" $recOk "avg=$($ind.receptionAverage.value) perf=$($ind.receptionPerfectPct.value)"
Check "indicadores: eficiencia de ataque 0.25 (n=4)" $atkOk "value=$($ind.attackEfficiency.value)"
Check "indicadores: efectividad de defensa 75 (n=4)" $defOk "value=$($ind.defenseEffectiveness.value)"
Check "indicadores agrupados por semana (>= 1 periodo)" ($stats.Status -eq 200 -and @($stats.Json.periods).Count -ge 1) "periods=$(@($stats.Json.periods).Count)"

$statsMatchEmpty = CallApi "GET" "/api/v1/stats/players/$p1Id`?sessionType=match&from=2026-12-01T00:00:00Z&to=2027-03-01T00:00:00Z" $null $coach $academyId
Check "sin datos en partidos: indicadores null y attempts 0 (no cero)" ($statsMatchEmpty.Status -eq 200 -and $null -eq $statsMatchEmpty.Json.total.indicators.serveQuality.value -and $statsMatchEmpty.Json.total.indicators.serveQuality.attempts -eq 0) "value=$($statsMatchEmpty.Json.total.indicators.serveQuality.value)"

# ---------------------------------------------------------------- crear sesión offline + pull incremental
$offlineSessionId = [guid]::NewGuid().ToString()
$offAttId = [guid]::NewGuid().ToString()
$offActId = [guid]::NewGuid().ToString()
$offlineBatch = @(
  (New-Mutation "session" $offlineSessionId "create" $null @{ teamId = $teamId; sessionType = "PracticeFree"; startedAt = "2027-01-06T22:00:00Z"; notes = "Creada sin conexión" }),
  (New-Mutation "attendance" $offAttId "upsert" $null @{ sessionId = $offlineSessionId; playerId = $p2Id; status = "Present" }),
  (New-Mutation "action_entry" $offActId "create" $null @{ sessionId = $offlineSessionId; playerId = $p2Id; fundamental = "Serve"; rating = 4 })
)
$offlinePush = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = $offlineBatch } $coach $academyId
Check "sesión creada offline + asistencia + acción = 3 aplicadas" ($offlinePush.Status -eq 200 -and $offlinePush.Json.applied -eq 3) "status=$($offlinePush.Status) applied=$($offlinePush.Json.applied) results=$($offlinePush.Json.results | ForEach-Object { $_.status + ':' + $_.error } )"

$pull = CallApi "GET" "/api/v1/sync/pull?cursor=$cursor0&limit=500" $null $coach $academyId
$entityTypes = @($pull.Json.changes | ForEach-Object { $_.entity })
Check "pull incremental trae la sesión offline, asistencia y acción" ($pull.Status -eq 200 -and ($entityTypes -contains "session") -and ($entityTypes -contains "attendance") -and ($entityTypes -contains "action_entry") -and $pull.Json.nextCursor -gt $cursor0) "status=$($pull.Status) changes=$($pull.Json.changes.Count)"
$pull2 = CallApi "GET" "/api/v1/sync/pull?cursor=$($pull.Json.nextCursor)&limit=500" $null $coach $academyId
Check "pull desde el nuevo cursor no trae cambios repetidos" ($pull2.Status -eq 200 -and @($pull2.Json.changes).Count -eq 0 -and $pull2.Json.hasMore -eq $false) "changes=$(@($pull2.Json.changes).Count)"

# ---------------------------------------------------------------- cierre de sesión, rechazo y anulación por entrenador
$sumForClose = CallApi "GET" "/api/v1/sessions/$sessionId" $null $coach $academyId
$closePush = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @((New-Mutation "session" $sessionId "close" $sumForClose.Json.version @{ reason = "fin de práctica" })) } $coach $academyId
Check "cerrar sesión por sync = applied" ($closePush.Status -eq 200 -and $closePush.Json.results[0].status -eq "applied") "status=$($closePush.Json.results[0].status)"

$lateAction = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @((New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Serve"; rating = 4 })) } $coach $academyId
Check "acción en sesión cerrada = rejected session_closed" ($lateAction.Json.results[0].status -eq "rejected" -and $lateAction.Json.results[0].error -like "session_closed*") "status=$($lateAction.Json.results[0].status) err=$($lateAction.Json.results[0].error)"

$voidAfterClose = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @((New-Mutation "action_entry" $serveTwoId "void" $null @{ reason = "corrección posterior" })) } $coach $academyId
Check "entrenador anula acción en sesión cerrada = applied" ($voidAfterClose.Status -eq 200 -and $voidAfterClose.Json.results[0].status -eq "applied") "status=$($voidAfterClose.Json.results[0].status)"

# ---------------------------------------------------------------- partido (rival, marcador, acción)
$match = CallApi "POST" "/api/v1/sessions" @{ teamId = $teamId; sessionType = "Match"; opponent = "Rival" } $coach $academyId
Check "crear sesión de partido = 201" ($match.Status -eq 201) "status=$($match.Status)"
$matchId = $match.Json.id
$matchPatch = CallApi "PATCH" "/api/v1/sessions/$matchId/match" @{ opponent = "Rival FC"; setsJson = "[[25,20],[25,18]]"; teamScore = 2; opponentScore = 0 } $coach $academyId
Check "marcador del partido = 200" ($matchPatch.Status -eq 200 -and $matchPatch.Json.opponent -eq "Rival FC" -and $matchPatch.Json.teamScore -eq 2) "status=$($matchPatch.Status)"
$matchAction = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @((New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $matchId; playerId = $p1Id; fundamental = "Attack"; rating = 2 })) } $coach $academyId
$matchStats = CallApi "GET" "/api/v1/stats/players/$p1Id`?sessionType=match&from=2026-12-01T00:00:00Z&to=2027-03-01T00:00:00Z" $null $coach $academyId
Check "partido separado de prácticas: eficiencia de ataque 1.0 (n=1)" ($matchAction.Json.applied -eq 1 -and (Close-Number $matchStats.Json.total.indicators.attackEfficiency.value 1) -and $matchStats.Json.total.indicators.attackEfficiency.attempts -eq 1) "value=$($matchStats.Json.total.indicators.attackEfficiency.value)"
$practiceStats = CallApi "GET" "/api/v1/stats/players/$p1Id`?sessionType=practice&from=2026-12-01T00:00:00Z&to=2027-03-01T00:00:00Z" $null $coach $academyId
Check "las prácticas no cambian por el partido (ataque sigue 0.25)" (Close-Number $practiceStats.Json.total.indicators.attackEfficiency.value 0.25)

# ---------------------------------------------------------------- asistencia y comentarios
$att = CallApi "GET" "/api/v1/stats/players/$p1Id/attendance`?from=2026-12-01T00:00:00Z&to=2027-03-01T00:00:00Z" $null $coach $academyId
Check "estadística de asistencia: 4 convocatorias, 1 tarde, 1 excusa => 33.33%" ($att.Status -eq 200 -and $att.Json.calledUp -eq 4 -and $att.Json.late -eq 1 -and $att.Json.excused -eq 1 -and (Close-Number $att.Json.attendancePct 33.3333)) "called=$($att.Json.calledUp) late=$($att.Json.late) excused=$($att.Json.excused) pct=$($att.Json.attendancePct)"

$comment = CallApi "POST" "/api/v1/players/$p1Id/comments" @{ body = "Buen trabajo en saque"; sessionId = $sessionId } $coach $academyId
Check "entrenador comenta la ficha = 201" ($comment.Status -eq 201) "status=$($comment.Status)"
$gComments = CallApi "GET" "/api/v1/players/$p1Id/comments" $null $guardian $academyId
Check "acudiente ve el comentario (1)" ($gComments.Status -eq 200 -and @($gComments.Json).Count -eq 1) "count=$(@($gComments.Json).Count)"
$delComment = CallApi "DELETE" "/api/v1/comments/$($comment.Json.id)" $null $coach $academyId
Check "entrenador elimina su comentario = 204" ($delComment.Status -eq 204) "status=$($delComment.Status)"
$gComments2 = CallApi "GET" "/api/v1/players/$p1Id/comments" $null $guardian $academyId
Check "comentario eliminado ya no se muestra" (@($gComments2.Json).Count -eq 0) "count=$(@($gComments2.Json).Count)"

# ---------------------------------------------------------------- permisos de sync
$gBoot = CallApi "GET" "/api/v1/sync/bootstrap" $null $guardian $academyId
Check "acudiente no puede sincronizar cancha (bootstrap) = 403" ($gBoot.Status -eq 403) "status=$($gBoot.Status)"
$gPush = CallApi "POST" "/api/v1/sync/push" @{ deviceId = "x"; mutations = @((New-Mutation "attendance" ([guid]::NewGuid().ToString()) "upsert" $null @{ sessionId = $sessionId; playerId = $p1Id; status = "Present" })) } $guardian $academyId
Check "acudiente no puede empujar mutaciones = 403" ($gPush.Status -eq 403) "status=$($gPush.Status)"

$ready = CallApi "GET" "/health/ready"
Check "health/ready = 200 healthy" ($ready.Status -eq 200 -and $ready.Json.status -eq "healthy") "status=$($ready.Status)"

Write-Output ""
if ($script:failures -eq 0) {
  Write-Output "SMOKE_PHASE2_OK (academia=$academyId)"
  exit 0
} else {
  Write-Output "SMOKE_PHASE2_FAILED failures=$($script:failures)"
  exit 1
}
