# smoke-phase4.ps1
# Prueba de humo end-to-end de la Fase 4 (Cuotas) contra un API desplegado:
#   cuota con propósito y reglas aceptadas, cargos por frecuencia, libro mayor inmutable
#   (saldo = pagos − compras − devoluciones), pagos y correcciones, exoneración, estados derivados,
#   entregas de balón con sorteo auditable y ronda, confirmación del acudiente, retiros antes/después
#   del balón, ingreso tardío, cuota por práctica ligada al cierre de sesión, exportes y privacidad.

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

function CallDownload {
  param([string]$Path, [string]$Token, [string]$AcademyId)
  $headers = @{ Authorization = "Bearer $Token"; "X-Academy-Id" = $AcademyId }
  try {
    $resp = Invoke-WebRequest -Method GET -Uri "$BaseUrl$Path" -Headers $headers -TimeoutSec 60 -UseBasicParsing
    $prefix = ""
    if ($resp.Content -is [byte[]]) {
      $bytes = [byte[]]$resp.Content
      $prefix = [Text.Encoding]::ASCII.GetString($bytes, 0, [Math]::Min(5, $bytes.Length))
    } else {
      $text = [string]$resp.Content
      if ($text.Length -ge 5) { $prefix = $text.Substring(0, 5) }
    }
    return [pscustomobject]@{ Status = [int]$resp.StatusCode; ContentType = [string]$resp.Headers['Content-Type']; Length = [int]$resp.RawContentLength; Prefix = $prefix }
  } catch {
    $r = $_.Exception.Response
    return [pscustomobject]@{ Status = $(if ($r) { [int]$r.StatusCode } else { 0 }); ContentType = ""; Length = 0; Prefix = "" }
  }
}

function Check {
  param([string]$Name, [bool]$Condition, [string]$Detail = "")
  if ($Condition) { Write-Output "OK    $Name" }
  else { $script:failures++; Write-Output "FAIL  $Name $Detail" }
}

function Close-Number {
  param($Actual, [double]$Expected, [double]$Tolerance = 0.01)
  if ($null -eq $Actual) { return $false }
  return ([Math]::Abs([double]$Actual - $Expected) -le $Tolerance)
}

function New-Mutation {
  param([string]$Entity, [string]$EntityId, [string]$Op, $BaseVersion = $null, $Payload = $null)
  return @{
    mutationId = [guid]::NewGuid().ToString(); entity = $Entity; entityId = $EntityId; op = $Op
    baseVersion = $BaseVersion; payload = $Payload; clientRecordedAt = (Get-Date).ToUniversalTime().ToString("o")
  }
}

$ts = Get-Date -Format "HHmmss"
$userPassword = "Smoke-" + [Guid]::NewGuid().ToString("N").Substring(0, 14)
$device = "smoke4-" + $ts

# ---------------------------------------------------------------- setup
$login = CallApi "POST" "/api/v1/auth/login" @{ email = $PlatformAdminEmail; password = $PlatformAdminPassword; deviceId = $device }
Check "login plataforma 200" ($login.Status -eq 200)
$pt = $login.Json.accessToken

$aca = CallApi "POST" "/api/v1/platform/academies" @{ name = "Academia F4 $ts"; slug = "f4-$ts"; adminEmail = "admin-f4-$ts@voleyapp.local" } $pt
$academyId = $aca.Json.id
$adminAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $aca.Json.adminInvitation.token; fullName = "Admin F4"; password = $userPassword; deviceId = $device }
Check "academia F4 y admin listos" ($aca.Status -eq 201 -and $adminAcc.Status -eq 200)
$admin = $adminAcc.Json.accessToken

$cat = CallApi "POST" "/api/v1/categories" @{ name = "Sub-13"; sortOrder = 1 } $admin $academyId
$team = CallApi "POST" "/api/v1/teams" @{ categoryId = $cat.Json.id; name = "Pumas"; seasonLabel = "2027" } $admin $academyId
$teamId = $team.Json.id
$p1 = CallApi "POST" "/api/v1/players" @{ fullName = "Ana F4"; birthDate = "2013-01-01"; jerseyNumber = 4; teamId = $teamId } $admin $academyId
$p2 = CallApi "POST" "/api/v1/players" @{ fullName = "Bea F4"; birthDate = "2013-02-02"; jerseyNumber = 8; teamId = $teamId } $admin $academyId
$p1Id = $p1.Json.id
$p2Id = $p2.Json.id
$cInv = CallApi "POST" "/api/v1/invitations" @{ email = "coach-f4-$ts@voleyapp.local"; role = "Coach"; teamId = $teamId } $admin $academyId
$cAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $cInv.Json.token; fullName = "Coach F4"; password = $userPassword; deviceId = $device }
$coach = $cAcc.Json.accessToken
Check "equipo, dos jugadoras y entrenador listos" ($team.Status -eq 201 -and $p1.Status -eq 201 -and $p2.Status -eq 201 -and $cAcc.Status -eq 200)

function Invite-GuardianAndConsent {
  param([string]$PlayerId, [string]$Suffix)
  $inv = CallApi "POST" "/api/v1/invitations" @{ email = "acudiente-$Suffix-$ts@voleyapp.local"; role = "Guardian"; playerId = $PlayerId; relationship = "Madre" } $admin $academyId
  $acc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $inv.Json.token; fullName = "Acudiente $Suffix"; password = $userPassword; deviceId = $device }
  $consent = CallApi "POST" "/api/v1/players/$PlayerId/consents" @{ type = "DataProcessing"; policyVersion = "v1"; textHash = "sha256:smoke4" } $acc.Json.accessToken $academyId
  return [pscustomobject]@{ Token = $acc.Json.accessToken; UserId = $acc.Json.userId; Consent = $consent.Status }
}
$g1 = Invite-GuardianAndConsent $p1Id "1"
$g2 = Invite-GuardianAndConsent $p2Id "2"
$guardian = $g1.Token
$guardian2 = $g2.Token
Check "acudientes con consentimiento (jugadoras activas)" ($g1.Consent -eq 201 -and $g2.Consent -eq 201)

# cuenta de la jugadora P1 (para ver "mis cuotas")
$pInv = CallApi "POST" "/api/v1/invitations" @{ email = "jugadora-f4-$ts@voleyapp.local"; role = "Player"; playerId = $p1Id } $admin $academyId
$pAcc = CallApi "POST" "/api/v1/invitations/accept" @{ token = $pInv.Json.token; fullName = "Ana F4"; password = $userPassword; deviceId = $device }
$playerToken = $pAcc.Json.accessToken

$today = [DateTime]::UtcNow.Date
$monday = $today.AddDays(-(([int]$today.DayOfWeek + 6) % 7))
$startsOn = $monday.AddDays(-14).ToString("yyyy-MM-dd")
$todayStr = $today.ToString("yyyy-MM-dd")
$futureStr = $today.AddDays(60).ToString("yyyy-MM-dd")

# ---------------------------------------------------------------- 1) crear cuota semanal con sorteo
$feeReq = @{
  teamId = $teamId; name = "Balón Sub-13"; purpose = "Comprar balones para los entrenamientos del equipo"
  amount = 5; frequency = "Weekly"; startsOn = $startsOn; goalAmount = 100; goalDescription = "Fondo para balones"
  rulesText = "Aporte semanal de B/.5. El dinero se usa solo para los balones del equipo. El método de entrega lo define el entrenador y se notifica cualquier cambio."
  deliveryMethod = "Lottery"; ballPrice = 12.5
}
$fee = CallApi "POST" "/api/v1/fees" $feeReq $coach $academyId
Check "crear cuota (borrador, propósito obligatorio) = 201" ($fee.Status -eq 201 -and $fee.Json.status -eq "Draft" -and $fee.Json.purpose -eq $feeReq.purpose) "status=$($fee.Status)"
$feeId = $fee.Json.id

$noPurpose = CallApi "POST" "/api/v1/fees" @{ teamId = $teamId; name = "X"; purpose = "  "; amount = 5; frequency = "Unique"; startsOn = $todayStr; rulesText = "r"; deliveryMethod = "Manual" } $coach $academyId
Check "cuota sin propósito = 400" ($noPurpose.Status -eq 400) "status=$($noPurpose.Status)"

$add = CallApi "POST" "/api/v1/fees/$feeId/participants" @{ teamId = $teamId } $coach $academyId
Check "agregar participantes del equipo = 2" ($add.Status -eq 200 -and $add.Json.added -eq 2) "added=$($add.Json.added)"
$act = CallApi "POST" "/api/v1/fees/$feeId/activate" $null $coach $academyId
Check "activar cuota = 200 Active" ($act.Status -eq 200 -and $act.Json.status -eq "Active") "status=$($act.Status)"

$det0 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$accP1 = @($det0.Json.accounts | Where-Object { $_.playerId -eq $p1Id })[0]
Check "sin reglas aceptadas no hay cargos ni deuda (PendingAcceptance)" ($det0.Status -eq 200 -and $accP1.participantStatus -eq "PendingAcceptance" -and @($accP1.charges).Count -eq 0 -and (Close-Number $accP1.outstanding 0)) "status=$($det0.Status) charges=$(@($accP1.charges).Count)"

# reglas: el acudiente 1 acepta v1; luego el admin cambia reglas (v2) y el acudiente 2 debe aceptar la versión vigente
$parts = @($det0.Json.participants)
$part1 = @($parts | Where-Object { $_.playerId -eq $p1Id })[0]
$part2 = @($parts | Where-Object { $_.playerId -eq $p2Id })[0]

$acc1 = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part1.id)/accept-rules" @{ ruleVersion = 1; rulesTextHash = "sha256:reglas-v1" } $guardian $academyId
Check "acudiente 1 acepta reglas v1 => 3 cargos semanales (B/.15)" ($acc1.Status -eq 200 -and $acc1.Json.chargesCreated -eq 3 -and $acc1.Json.status -eq "Active") "status=$($acc1.Status) charges=$($acc1.Json.chargesCreated)"

$chg = CallApi "POST" "/api/v1/fees/$feeId/rules" @{ rulesText = "Aporte semanal de B/.5 (reglas v2). El dinero se usa solo para los balones del equipo." } $admin $academyId
Check "admin cambia reglas => versión 2" ($chg.Status -eq 200 -and $chg.Json.ruleVersion -eq 2) "status=$($chg.Status) v=$($chg.Json.ruleVersion)"
$acc2Old = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part2.id)/accept-rules" @{ ruleVersion = 1; rulesTextHash = "sha256:reglas-v1" } $guardian2 $academyId
Check "aceptar versión de reglas obsoleta = 409" ($acc2Old.Status -eq 409) "status=$($acc2Old.Status)"
$acc2 = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part2.id)/accept-rules" @{ ruleVersion = 2; rulesTextHash = "sha256:reglas-v2" } $guardian2 $academyId
Check "acudiente 2 acepta reglas v2 => 3 cargos semanales" ($acc2.Status -eq 200 -and $acc2.Json.chargesCreated -eq 3) "status=$($acc2.Status) charges=$($acc2.Json.chargesCreated)"
$accAdmin = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part1.id)/accept-rules" @{ ruleVersion = 2; rulesTextHash = "x" } $admin $academyId
Check "admin no acepta reglas en nombre del acudiente = 403" ($accAdmin.Status -eq 403) "status=$($accAdmin.Status)"

$det1 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$a1 = @($det1.Json.accounts | Where-Object { $_.playerId -eq $p1Id })[0]
Check "3 cargos de B/.5 vencidos (semanas pasadas) => deuda 15, estados Overdue" (@($a1.charges).Count -eq 3 -and (Close-Number $a1.outstanding 15) -and @($a1.charges | Where-Object { $_.status -eq "Overdue" }).Count -eq 3) "out=$($a1.outstanding) st=$($a1.charges.status -join ',')"
Check "saldo inicial de la cuota = 0" ((Close-Number $det1.Json.fee.potBalance 0)) "pot=$($det1.Json.fee.potBalance)"

# ---------------------------------------------------------------- 2) pagos, estados derivados y corrección sin borrar
$payBlocked = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p1Id; amount = 5; method = "cash" } $guardian $academyId
Check "acudiente no registra pagos = 403" ($payBlocked.Status -eq 403) "status=$($payBlocked.Status)"
$payBad = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p1Id; amount = 0; method = "cash" } $coach $academyId
Check "pago con monto 0 = 400" ($payBad.Status -eq 400) "status=$($payBad.Status)"

$pay1 = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p1Id; amount = 20; method = "cash"; reference = "Recibo 001"; notes = "Aporte de 4 semanas" } $coach $academyId
Check "pago P1 B/.20 = 201" ($pay1.Status -eq 201 -and (Close-Number $pay1.Json.amount 20)) "status=$($pay1.Status)"
$pay2 = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p2Id; amount = 5; method = "yappy"; reference = "Y-123" } $coach $academyId
Check "pago P2 B/.5 = 201" ($pay2.Status -eq 201) "status=$($pay2.Status)"

$det2 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$a1 = @($det2.Json.accounts | Where-Object { $_.playerId -eq $p1Id })[0]
$a2 = @($det2.Json.accounts | Where-Object { $_.playerId -eq $p2Id })[0]
Check "P1 con B/.20: 3 cargos Paid, saldo 0 y crédito a favor 5" (@($a1.charges | Where-Object { $_.status -eq "Paid" }).Count -eq 3 -and (Close-Number $a1.outstanding 0) -and (Close-Number $a1.creditBalance 5)) "paid=$(@($a1.charges | Where-Object { $_.status -eq 'Paid' }).Count) out=$($a1.outstanding) credit=$($a1.creditBalance)"
Check "P2 con B/.5: 1 cargo Paid y 2 Overdue (deuda 10)" (@($a2.charges | Where-Object { $_.status -eq "Paid" }).Count -eq 1 -and @($a2.charges | Where-Object { $_.status -eq "Overdue" }).Count -eq 2 -and (Close-Number $a2.outstanding 10)) "out=$($a2.outstanding)"
Check "caja de la cuota = pagos (25) y recaudado = 25" ((Close-Number $det2.Json.fee.potBalance 25) -and (Close-Number $det2.Json.fee.collected 25)) "pot=$($det2.Json.fee.potBalance)"

$corrBad = CallApi "POST" "/api/v1/fees/$feeId/payments/$($pay1.Json.id)/correct" @{ amount = 10; method = "transfer"; reason = "" } $coach $academyId
Check "corrección sin motivo = 400" ($corrBad.Status -eq 400) "status=$($corrBad.Status)"
$corr = CallApi "POST" "/api/v1/fees/$feeId/payments/$($pay1.Json.id)/correct" @{ amount = 10; paidOn = $todayStr; method = "transfer"; reference = "Transf 777"; reason = "Monto mal anotado" } $coach $academyId
Check "corregir pago: reversa el original y registra uno nuevo = 201" ($corr.Status -eq 201 -and $corr.Json.reversalOf -eq $pay1.Json.id -and $corr.Json.payment.correctsPaymentId -eq $pay1.Json.id -and (Close-Number $corr.Json.payment.amount 10)) "status=$($corr.Status)"
$corrAgain = CallApi "POST" "/api/v1/fees/$feeId/payments/$($pay1.Json.id)/correct" @{ amount = 5; method = "cash"; reason = "otra" } $coach $academyId
Check "corregir dos veces el mismo pago = 409" ($corrAgain.Status -eq 409) "status=$($corrAgain.Status)"

$det3 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$a1 = @($det3.Json.accounts | Where-Object { $_.playerId -eq $p1Id })[0]
Check "tras corrección: P1 pagó neto 10 => 2 Paid + 1 Overdue (deuda 5), caja = 15" (@($a1.charges | Where-Object { $_.status -eq "Paid" }).Count -eq 2 -and (Close-Number $a1.outstanding 5) -and (Close-Number $det3.Json.fee.potBalance 15)) "paid=$(@($a1.charges | Where-Object { $_.status -eq 'Paid' }).Count) out=$($a1.outstanding) pot=$($det3.Json.fee.potBalance)"

# ---------------------------------------------------------------- 3) exoneración (P2)
$det3 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$part2 = @($det3.Json.participants | Where-Object { $_.playerId -eq $p2Id })[0]
$exempt = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part2.id)/exempt" @{ reason = "Beca deportiva" } $coach $academyId
Check "exonerar saldo pendiente de P2 (B/.10) = 200" ($exempt.Status -eq 200 -and (Close-Number $exempt.Json.exempted 10)) "status=$($exempt.Status) exempted=$($exempt.Json.exempted)"
$det4 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$a2 = @($det4.Json.accounts | Where-Object { $_.playerId -eq $p2Id })[0]
Check "P2 queda con cargos Exempted, deuda 0 y la caja no cambia (15)" (@($a2.charges | Where-Object { $_.status -eq "Exempted" }).Count -eq 2 -and (Close-Number $a2.outstanding 0) -and (Close-Number $det4.Json.fee.potBalance 15)) "exempted=$(@($a2.charges | Where-Object { $_.status -eq 'Exempted' }).Count) out=$($a2.outstanding) pot=$($det4.Json.fee.potBalance)"
$exemptAgain = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part2.id)/exempt" @{ reason = "otra" } $coach $academyId
Check "exonerar sin saldo pendiente = 409" ($exemptAgain.Status -eq 409) "status=$($exemptAgain.Status)"

# ---------------------------------------------------------------- 4) ingreso tardío "ponerse al día" + retiro antes del balón (devolución)
$p3 = CallApi "POST" "/api/v1/players" @{ fullName = "Carla F4"; birthDate = "2013-03-03"; jerseyNumber = 11; teamId = $teamId } $admin $academyId
$p3Id = $p3.Json.id
$g3 = Invite-GuardianAndConsent $p3Id "3"
$add3 = CallApi "POST" "/api/v1/fees/$feeId/participants" @{ playerIds = @($p3Id); startMode = "CatchUp" } $coach $academyId
Check "ingreso tardío con catch-up = 1 participante agregada" ($add3.Status -eq 200 -and $add3.Json.added -eq 1) "status=$($add3.Status)"
$det5 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$part3 = @($det5.Json.participants | Where-Object { $_.playerId -eq $p3Id })[0]
$acc3 = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part3.id)/accept-rules" @{ ruleVersion = 2; rulesTextHash = "sha256:reglas-v2" } $g3.Token $academyId
Check "catch-up genera los 3 cargos desde el inicio de la cuota (B/.15)" ($acc3.Status -eq 200 -and $acc3.Json.chargesCreated -eq 3) "status=$($acc3.Status) charges=$($acc3.Json.chargesCreated)"
$pay3 = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p3Id; amount = 15; method = "cash" } $coach $academyId
Check "P3 paga B/.15 (caja 30)" ($pay3.Status -eq 201) "status=$($pay3.Status)"
$w3 = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part3.id)/withdraw" @{ decision = "Refund"; reason = "Se cambió de colegio" } $coach $academyId
Check "retiro antes del balón con devolución = B/.15" ($w3.Status -eq 200 -and $w3.Json.decision -eq "Refund" -and (Close-Number $w3.Json.amount 15) -and $w3.Json.hasReceivedBall -eq $false) "status=$($w3.Status) amount=$($w3.Json.amount)"
$det6 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$a3 = @($det6.Json.accounts | Where-Object { $_.playerId -eq $p3Id })[0]
Check "tras retiro: P3 Withdrawn, deuda 0 y caja = 15 (25+15−15−10? => 15)" ($a3.participantStatus -eq "Withdrawn" -and (Close-Number $a3.outstanding 0) -and (Close-Number $det6.Json.fee.potBalance 15)) "pot=$($det6.Json.fee.potBalance) out=$($a3.outstanding)"

# ---------------------------------------------------------------- 5) entregas de balón: sorteo, rondas, fondos, confirmación
$noDraw = CallApi "POST" "/api/v1/fees/$feeId/deliveries" @{ playerId = $p1Id; roundNo = 1 } $coach $academyId
Check "entregar sin sorteo (método Lottery) = 409" ($noDraw.Status -eq 409) "status=$($noDraw.Status)"
$draw1 = CallApi "POST" "/api/v1/fees/$feeId/deliveries/draw" @{ roundNo = 1 } $coach $academyId
$order1 = @($draw1.Json.order)
Check "sorteo ronda 1 = 200 con semilla y orden de 2 (solo activas)" ($draw1.Status -eq 200 -and $order1.Count -eq 2 -and $draw1.Json.seed -and $draw1.Json.order.Count -eq 2) "status=$($draw1.Status) order=$($order1.Count)"
$draw1Dup = CallApi "POST" "/api/v1/fees/$feeId/deliveries/draw" @{ roundNo = 1 } $coach $academyId
Check "repetir el sorteo de la misma ronda = 409" ($draw1Dup.Status -eq 409) "status=$($draw1Dup.Status)"
$draw2Early = CallApi "POST" "/api/v1/fees/$feeId/deliveries/draw" @{ roundNo = 2 } $coach $academyId
Check "sorteo ronda 2 antes de completar la ronda 1 = 409 (regla de rondas)" ($draw2Early.Status -eq 409) "status=$($draw2Early.Status)"

$wrong = CallApi "POST" "/api/v1/fees/$feeId/deliveries" @{ playerId = $order1[1]; roundNo = 1 } $coach $academyId
Check "entregar fuera del orden del sorteo = 409" ($wrong.Status -eq 409) "status=$($wrong.Status)"
$del1 = CallApi "POST" "/api/v1/fees/$feeId/deliveries" @{ playerId = $order1[0]; roundNo = 1 } $coach $academyId
Check "primera entrega ronda 1 (B/.12.50) = 201 y caja 2.50" ($del1.Status -eq 201 -and (Close-Number $del1.Json.delivery.unitCost 12.5) -and (Close-Number $del1.Json.potBalance 2.5)) "status=$($del1.Status) pot=$($del1.Json.potBalance) body=$($del1.Json | ConvertTo-Json -Compress -Depth 4)"
$del2Poor = CallApi "POST" "/api/v1/fees/$feeId/deliveries" @{ playerId = $order1[1]; roundNo = 1 } $coach $academyId
$poorMsg = ([string]$del2Poor.Json.detail) + " " + ([string]$del2Poor.Json.title)
Check "segunda entrega sin fondos suficientes = 409 (faltante visible)" ($del2Poor.Status -eq 409 -and $poorMsg -match "Fondos insuficientes") "status=$($del2Poor.Status) msg=$poorMsg"
$delId1 = $del1.Json.delivery.id

$payExtra1 = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p1Id; amount = 10; method = "cash" } $coach $academyId
Check "P1 paga B/.10 más (caja 12.50, P1 saldo 0 y crédito 5)" ($payExtra1.Status -eq 201) "status=$($payExtra1.Status)"
$det7 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$ord1Ids = @($order1 | ForEach-Object { [string]$_ })
$firstId = $ord1Ids[0]; $secondId = $ord1Ids[1]
$det7b = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$a1 = @($det7b.Json.accounts | Where-Object { $_.playerId -eq $p1Id })[0]
Check "P1 con 10 pagados + 10 extra: deuda 0" ((Close-Number $a1.outstanding 0) -and (Close-Number $det7.Json.fee.potBalance 12.5)) "out=$($a1.outstanding) pot=$($det7.Json.fee.potBalance)"
$del2 = CallApi "POST" "/api/v1/fees/$feeId/deliveries" @{ playerId = $order1[1]; roundNo = 1 } $coach $academyId
Check "segunda entrega ronda 1 con fondos = 201 y caja 0" ($del2.Status -eq 201 -and (Close-Number $del2.Json.potBalance 0)) "status=$($del2.Status) pot=$($del2.Json.potBalance)"

$draw2 = CallApi "POST" "/api/v1/fees/$feeId/deliveries/draw" @{ roundNo = 2 } $coach $academyId
$order2 = @($draw2.Json.order)
Check "ronda 1 completa => sorteo ronda 2 = 200" ($draw2.Status -eq 200 -and @($order2).Count -eq 2) "status=$($draw2.Status)"
$payA = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p1Id; amount = 12.5; method = "cash" } $coach $academyId
$payB = CallApi "POST" "/api/v1/fees/$feeId/payments" @{ playerId = $p2Id; amount = 12.5; method = "cash" } $coach $academyId
$del3 = CallApi "POST" "/api/v1/fees/$feeId/deliveries" @{ playerId = $order2[0]; roundNo = 2 } $coach $academyId
$del4 = CallApi "POST" "/api/v1/fees/$feeId/deliveries" @{ playerId = $order2[1]; roundNo = 2 } $coach $academyId
Check "ronda 2 entregada a ambas (caja 0)" ($payA.Status -eq 201 -and $payB.Status -eq 201 -and $del3.Status -eq 201 -and $del4.Status -eq 201 -and (Close-Number $del4.Json.potBalance 0)) "s=$($del3.Status),$($del4.Status) pot=$($del4.Json.potBalance)"

# confirmación del acudiente (solo el suyo)
$del4Player = if ($order2[1] -eq $p1Id) { $p1Id } else { $p2Id }
$otherGuardian = if ($del4Player -eq $p1Id) { $guardian2 } else { $guardian }
$mineGuardian = if ($del4Player -eq $p1Id) { $guardian } else { $guardian2 }
$confirmBad = CallApi "POST" "/api/v1/fees/$feeId/deliveries/$($del4.Json.delivery.id)/confirm" $null $otherGuardian $academyId
Check "otro acudiente no confirma la entrega = 403" ($confirmBad.Status -eq 403) "status=$($confirmBad.Status)"
$confirm = CallApi "POST" "/api/v1/fees/$feeId/deliveries/$($del4.Json.delivery.id)/confirm" $null $mineGuardian $academyId
Check "el acudiente confirma la entrega = 200 guardianConfirmed" ($confirm.Status -eq 200 -and $confirm.Json.guardianConfirmed -eq $true) "status=$($confirm.Status)"

# ---------------------------------------------------------------- 6) retiro después del balón: diferencia aportado vs valor del balón
$det8 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
$a2 = @($det8.Json.accounts | Where-Object { $_.playerId -eq $p2Id })[0]
# P2 aportó: 5 (primer pago) + 12.5 (ronda 2) = 17.5; recibió 2 balones = 25 => diferencia -7.5
$part2 = @($det8.Json.participants | Where-Object { $_.playerId -eq $p2Id })[0]
$w2 = CallApi "POST" "/api/v1/fees/$feeId/participants/$($part2.id)/withdraw" @{ decision = "Refund"; reason = "Cambio de equipo" } $coach $academyId
Check "retiro tras recibir balones: muestra diferencia aportado(17.5) − balones(25) = −7.5 y no devuelve" ($w2.Status -eq 200 -and $w2.Json.hasReceivedBall -eq $true -and (Close-Number $w2.Json.differenceShown -7.5) -and (Close-Number $w2.Json.amount 0)) "status=$($w2.Status) diff=$($w2.Json.differenceShown) amount=$($w2.Json.amount)"
$det9 = CallApi "GET" "/api/v1/fees/$feeId" $null $coach $academyId
Check "saldo de la cuota = pagos − compras − devoluciones (caja 0; recaudado 65; gastado 65)" ((Close-Number $det9.Json.fee.potBalance 0) -and (Close-Number $det9.Json.fee.collected 65) -and (Close-Number $det9.Json.fee.spent 65)) "pot=$($det9.Json.fee.potBalance) collected=$($det9.Json.fee.collected) spent=$($det9.Json.fee.spent)"

# ---------------------------------------------------------------- 7) vista del acudiente/jugadora (privacidad) y método de entrega
$my = CallApi "GET" "/api/v1/fees/$feeId/my" $null $guardian $academyId
$myJson = ($my.Json | ConvertTo-Json -Depth 10)
Check "acudiente ve su cuota: 4 pagos propios (1 reversado, sin borrar) y avance de la meta 65 %" ($my.Status -eq 200 -and $my.Json.myParticipations.Count -eq 1 -and $my.Json.myParticipations[0].payments.Count -eq 4 -and @($my.Json.myParticipations[0].payments | Where-Object { $_.reversed -eq $true }).Count -eq 1 -and (Close-Number $my.Json.goalProgressPct 65)) "status=$($my.Status) pays=$($my.Json.myParticipations[0].payments.Count) pct=$($my.Json.goalProgressPct)"
Check "la vista del acudiente NO contiene nombres ni datos de otras jugadoras" ($myJson -notmatch "Bea F4" -and $myJson -notmatch "Carla F4") "contains other player"
$myPlayer = CallApi "GET" "/api/v1/fees/$feeId/my" $null $playerToken $academyId
Check "la jugadora ve su propia cuota = 200" ($myPlayer.Status -eq 200 -and $myPlayer.Json.myParticipations.Count -eq 1) "status=$($myPlayer.Status)"
$mineList = CallApi "GET" "/api/v1/fees/mine" $null $guardian $academyId
Check "listado /fees/mine del acudiente incluye la cuota" ($mineList.Status -eq 200 -and @($mineList.Json | Where-Object { $_.feeId -eq $feeId }).Count -eq 1) "status=$($mineList.Status) count=$(@($mineList.Json).Count)"

$method = CallApi "POST" "/api/v1/fees/$feeId/delivery-method" @{ deliveryMethod = "Manual" } $coach $academyId
Check "cambiar método de entrega = 200 y registra evento" ($method.Status -eq 200 -and $method.Json.changed -eq $true) "status=$($method.Status)"
$gNotifs = CallApi "GET" "/api/v1/notifications" $null $guardian $academyId
$gTypes = @($gNotifs.Json | ForEach-Object { $_.type })
Check "el acudiente fue notificado: pago, entrega de balón y cambio de método" (($gTypes -contains "payment_registered") -and ($gTypes -contains "ball_delivery") -and ($gTypes -contains "fee_method_changed")) "types=$($gTypes -join ',')"
$events = CallApi "GET" "/api/v1/fees/$feeId/audit" $null $coach $academyId
$evTypes = @($events.Json | ForEach-Object { $_.type })
Check "bitácora de la cuota: sorteo, entrega, pago corregido, retiro, reglas, método" (($evTypes -contains "lottery_drawn") -and ($evTypes -contains "delivery_registered") -and ($evTypes -contains "payment_corrected") -and ($evTypes -contains "participant_withdrawn") -and ($evTypes -contains "rules_changed") -and ($evTypes -contains "method_changed")) "types=$($evTypes -join ',')"

# ---------------------------------------------------------------- 8) cuota por práctica ligada al cierre de sesión
$fee2Req = @{ teamId = $teamId; name = "Luz de cancha"; purpose = "Pagar la luz de la cancha en cada práctica"; amount = 2; frequency = "PerPractice"; startsOn = $todayStr; rulesText = "B/.2 por práctica asistida (presente o tarde)."; deliveryMethod = "Manual" }
$fee2 = CallApi "POST" "/api/v1/fees" $fee2Req $coach $academyId
$fee2Id = $fee2.Json.id
$addFee2 = CallApi "POST" "/api/v1/fees/$fee2Id/participants" @{ playerIds = @($p1Id, $p2Id) } $coach $academyId
$actFee2 = CallApi "POST" "/api/v1/fees/$fee2Id/activate" $null $coach $academyId
$detF2 = CallApi "GET" "/api/v1/fees/$fee2Id" $null $coach $academyId
$f2p1 = @($detF2.Json.participants | Where-Object { $_.playerId -eq $p1Id })[0]
$f2p2 = @($detF2.Json.participants | Where-Object { $_.playerId -eq $p2Id })[0]
$accF2a = CallApi "POST" "/api/v1/fees/$fee2Id/participants/$($f2p1.id)/accept-rules" @{ ruleVersion = 1; rulesTextHash = "sha256:luz" } $guardian $academyId
$accF2b = CallApi "POST" "/api/v1/fees/$fee2Id/participants/$($f2p2.id)/accept-rules" @{ ruleVersion = 1; rulesTextHash = "sha256:luz" } $guardian2 $academyId
Check "cuota por práctica: reglas aceptadas sin cargos iniciales" ($fee2.Status -eq 201 -and $accF2a.Status -eq 200 -and $accF2a.Json.chargesCreated -eq 0 -and $accF2b.Json.chargesCreated -eq 0) "s=$($fee2.Status) c=$($accF2a.Json.chargesCreated),$($accF2b.Json.chargesCreated)"

$sess = CallApi "POST" "/api/v1/sessions" @{ teamId = $teamId; sessionType = "PracticeFree" } $coach $academyId
$sessionId = $sess.Json.id
$attPush = CallApi "POST" "/api/v1/sync/push" @{ deviceId = $device; mutations = @(
    (New-Mutation "attendance" ([guid]::NewGuid().ToString()) "upsert" $null @{ sessionId = $sessionId; playerId = $p1Id; status = "Present" }),
    (New-Mutation "attendance" ([guid]::NewGuid().ToString()) "upsert" $null @{ sessionId = $sessionId; playerId = $p2Id; status = "Absent" }),
    (New-Mutation "action_entry" ([guid]::NewGuid().ToString()) "create" $null @{ sessionId = $sessionId; playerId = $p1Id; fundamental = "Serve"; rating = 4 })
  ) } $coach $academyId
$delF2Before = CallApi "GET" "/api/v1/fees/$fee2Id" $null $coach $academyId
Check "antes de cerrar la sesión no hay cargos por práctica" ($attPush.Status -eq 200 -and $attPush.Json.applied -eq 3 -and @($delF2Before.Json.accounts | ForEach-Object { $_.charges }).Count -eq 0) "applied=$($attPush.Json.applied)"

$close = CallApi "POST" "/api/v1/sessions/$sessionId/close" $null $coach $academyId
Check "cerrar sesión = 200" ($close.Status -eq 200 -and $close.Json.status -eq "Closed") "status=$($close.Status)"
$detF2b = CallApi "GET" "/api/v1/fees/$fee2Id" $null $coach $academyId
$f2a1 = @($detF2b.Json.accounts | Where-Object { $_.playerId -eq $p1Id })[0]
$f2a2 = @($detF2b.Json.accounts | Where-Object { $_.playerId -eq $p2Id })[0]
Check "al cerrar: solo la asistente (P1) recibe cargo de B/.2 (Pending, vence hoy)" (@($f2a1.charges).Count -eq 1 -and (Close-Number $f2a1.charges[0].amount 2) -and $f2a1.charges[0].status -eq "Pending" -and @($f2a2.charges).Count -eq 0) "p1=$(@($f2a1.charges).Count) st=$($f2a1.charges[0].status) p2=$(@($f2a2.charges).Count)"
$payF2 = CallApi "POST" "/api/v1/fees/$fee2Id/payments" @{ playerId = $p1Id; amount = 2; method = "cash" } $coach $academyId
$detF2c = CallApi "GET" "/api/v1/fees/$fee2Id" $null $coach $academyId
$f2a1c = @($detF2c.Json.accounts | Where-Object { $_.playerId -eq $p1Id })[0]
Check "pagar la cuota por práctica: cargo Paid y caja 2" ($payF2.Status -eq 201 -and $f2a1c.charges[0].status -eq "Paid" -and (Close-Number $detF2c.Json.fee.potBalance 2)) "st=$($f2a1c.charges[0].status) pot=$($detF2c.Json.fee.potBalance)"

# ---------------------------------------------------------------- 9) exportes Excel y PDF (solo personal autorizado)
$x1 = CallDownload "/api/v1/fees/$feeId/export?format=xlsx" $coach $academyId
$p1x = CallDownload "/api/v1/fees/$feeId/export?format=pdf" $coach $academyId
Check "exporte de cuota XLSX (zip 'PK') y PDF ('%PDF-') = 200" ($x1.Status -eq 200 -and $x1.Length -gt 1000 -and $p1x.Status -eq 200 -and $p1x.Length -gt 800 -and $p1x.Prefix -like "%PDF-*" -and $x1.Prefix -like "PK*") "xlsx=$($x1.Status)/$($x1.Length)/$($x1.Prefix) pdf=$($p1x.Status)/$($p1x.Length)/$($p1x.Prefix)"
$expDenied = CallApi "GET" "/api/v1/fees/$feeId/export?format=pdf" $null $guardian $academyId
Check "acudiente no exporta la cuota = 403" ($expDenied.Status -eq 403) "status=$($expDenied.Status)"
$sx = CallDownload "/api/v1/players/$p1Id/stats/export?format=xlsx" $coach $academyId
$sp = CallDownload "/api/v1/players/$p1Id/stats/export?format=pdf" $coach $academyId
Check "exporte de estadísticas de la jugadora XLSX y PDF = 200" ($sx.Status -eq 200 -and $sx.Length -gt 1000 -and $sp.Status -eq 200 -and $sp.Prefix -like "%PDF-*") "xlsx=$($sx.Status)/$($sx.Length) pdf=$($sp.Status)/$($sp.Length)/$($sp.Prefix)"
$sDenied = CallApi "GET" "/api/v1/players/$p1Id/stats/export?format=xlsx" $null $guardian $academyId
Check "acudiente no exporta estadísticas = 403" ($sDenied.Status -eq 403) "status=$($sDenied.Status)"

# aislamiento: otra academia no ve la cuota
$acaB = CallApi "POST" "/api/v1/platform/academies" @{ name = "Academia F4B $ts"; slug = "f4b-$ts"; adminEmail = "admin-f4b-$ts@voleyapp.local" } $pt
$accB = CallApi "POST" "/api/v1/invitations/accept" @{ token = $acaB.Json.adminInvitation.token; fullName = "Admin F4B"; password = $userPassword; deviceId = $device }
$cross = CallApi "GET" "/api/v1/fees/$feeId" $null $accB.Json.accessToken $acaB.Json.id
Check "otra academia no ve la cuota = 404" ($cross.Status -eq 404) "status=$($cross.Status)"

$ready = CallApi "GET" "/health/ready"
Check "health/ready = 200 healthy" ($ready.Status -eq 200 -and $ready.Json.status -eq "healthy") "status=$($ready.Status)"

Write-Output ""
if ($script:failures -eq 0) {
  Write-Output "SMOKE_PHASE4_OK (academia=$academyId, cuota=$feeId)"
  exit 0
} else {
  Write-Output "SMOKE_PHASE4_FAILED failures=$($script:failures)"
  exit 1
}
