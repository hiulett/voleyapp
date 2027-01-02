using System.Security.Claims;
using System.Text;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Fees;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Reports;

namespace VoleyApp.Api.Endpoints;

/// <summary>Exportación de pagos/cuotas y estadísticas a Excel y PDF para el personal autorizado.</summary>
public static class ExportEndpoints
{
    private static readonly string[] IndicatorColumns =
    [
        "Calidad saque", "n", "Aces %", "n", "Error saque %", "n", "Prom recepcion", "n",
        "Recepcion perfecta %", "n", "Eficiencia ataque", "n", "Efectividad defensa", "n"
    ];

    public static void MapExportEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/v1/fees/{id:guid}/export", ExportFee).WithTags("Reports").RequireAuthorization();
        app.MapGet("/api/v1/players/{playerId:guid}/stats/export", ExportPlayerStats).WithTags("Reports").RequireAuthorization();
        app.MapGet("/api/v1/players/{playerId:guid}/progress-card", ProgressCard).WithTags("Reports").RequireAuthorization();
    }

    /// <summary>Ficha de progreso de una página (PDF) para compartir con el acudiente: indicadores, asistencia e insignias.</summary>
    private static async Task<IResult> ProgressCard(
        Guid playerId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var player = await db.Players.AsNoTracking().FirstOrDefaultAsync(p => p.Id == playerId, ct)
            ?? throw new ApiException(404, "Jugadora no encontrada.");
        if (!await ac.StaffCoversPlayerAsync(playerId, ct))
        {
            throw new ApiException(403, "Solo el personal autorizado de la jugadora puede generar su ficha.");
        }

        var now = clock.UtcNow;
        var fromDate = now.AddDays(-120);
        var academyName = await db.Academies.AsNoTracking().Where(a => a.Id == ac.AcademyId).Select(a => a.Name).FirstOrDefaultAsync(ct) ?? "Academia";
        var teamName = await (
            from tp in db.TeamPlayers.AsNoTracking()
            join t in db.Teams.AsNoTracking() on tp.TeamId equals t.Id
            where tp.PlayerId == playerId && tp.LeftOn == null
            select t.Name).FirstOrDefaultAsync(ct);

        var sessionActs = await (
            from a in db.ActionEntries.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on a.SessionId equals s.Id
            where a.PlayerId == playerId && a.VoidedAt == null && (s.StartedAt ?? s.ScheduledStart) >= fromDate
            select new { a.Fundamental, a.Rating }).ToListAsync(ct);
        var matchActs = await (
            from a in db.ActionEntries.AsNoTracking()
            join m in db.Matches.AsNoTracking() on a.MatchId equals m.Id
            where a.PlayerId == playerId && a.VoidedAt == null && (m.StartedAt ?? m.ScheduledStart) >= fromDate
            select new { a.Fundamental, a.Rating }).ToListAsync(ct);
        var practice = sessionActs.Select(r => (r.Fundamental, r.Rating)).ToList();
        var match = matchActs.Select(r => (r.Fundamental, r.Rating)).ToList();
        var totalInd = StatsCalculator.Compute(ActionAggregate.FromActions(practice.Concat(match)));
        var practiceInd = StatsCalculator.Compute(ActionAggregate.FromActions(practice));
        var matchInd = StatsCalculator.Compute(ActionAggregate.FromActions(match));

        var calledSessionIds = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on sp.SessionId equals s.Id
            where sp.PlayerId == playerId && sp.CalledUp && (s.StartedAt ?? s.ScheduledStart) >= fromDate
            select s.Id).ToListAsync(ct);
        var calledMatchIds = await (
            from sp in db.SessionPlayers.AsNoTracking()
            join m in db.Matches.AsNoTracking() on sp.MatchId equals m.Id
            where sp.PlayerId == playerId && sp.CalledUp && (m.StartedAt ?? m.ScheduledStart) >= fromDate
            select m.Id).ToListAsync(ct);
        var calledIds = calledSessionIds.Concat(calledMatchIds).ToList();
        var sessionStatuses = await db.Attendance.AsNoTracking()
            .Where(a => a.PlayerId == playerId && a.SessionId != null && calledSessionIds.Contains(a.SessionId.Value))
            .Select(a => a.Status).ToListAsync(ct);
        var matchStatuses = await db.Attendance.AsNoTracking()
            .Where(a => a.PlayerId == playerId && a.MatchId != null && calledMatchIds.Contains(a.MatchId.Value))
            .Select(a => a.Status).ToListAsync(ct);
        var statuses = sessionStatuses.Concat(matchStatuses).ToList();
        var present = statuses.Count(s => s == AttendanceStatus.Present);
        var late = statuses.Count(s => s == AttendanceStatus.Late);
        var absent = statuses.Count(s => s == AttendanceStatus.Absent);
        var excused = statuses.Count(s => s == AttendanceStatus.Excused);
        var attendancePct = StatsCalculator.AttendancePercent(present, late, excused, calledIds.Count);
        var badgeCount = await db.PlayerBadges.AsNoTracking().CountAsync(b => b.PlayerId == playerId, ct);

        static string Fmt(IndicatorValue v, string format) => v.Value is null
            ? "Sin datos"
            : $"{v.Value.Value.ToString(format, System.Globalization.CultureInfo.InvariantCulture)} | n={v.Attempts}";

        var lines = new List<string>
        {
            $"Academia: {academyName}",
            $"Equipo: {teamName ?? "(sin equipo)"}",
            $"Jugadora: {player.FullName}{(player.JerseyNumber != null ? $" (#{player.JerseyNumber})" : string.Empty)}",
            $"Generado: {now:yyyy-MM-dd HH:mm} UTC | Periodo: ultimos 120 dias",
            string.Empty,
            "INDICADORES DE JUEGO (practicas + partidos)",
            $"  Calidad de saque: {Fmt(totalInd.ServeQuality, "0.00")}",
            $"  Puntos directos de saque: {Fmt(totalInd.ServeAcesPct, "0.0")}%",
            $"  Error de saque: {Fmt(totalInd.ServeErrorPct, "0.0")}%",
            $"  Promedio de recepcion: {Fmt(totalInd.ReceptionAverage, "0.00")}",
            $"  Recepcion perfecta: {Fmt(totalInd.ReceptionPerfectPct, "0.0")}%",
            $"  Eficiencia de ataque: {Fmt(totalInd.AttackEfficiency, "0.000")}",
            $"  Efectividad de defensa: {Fmt(totalInd.DefenseEffectiveness, "0.0")}%",
            string.Empty,
            "SOLO PRACTICAS",
            $"  Calidad de saque: {Fmt(practiceInd.ServeQuality, "0.00")}",
            $"  Promedio de recepcion: {Fmt(practiceInd.ReceptionAverage, "0.00")}",
            $"  Eficiencia de ataque: {Fmt(practiceInd.AttackEfficiency, "0.000")}",
            $"  Efectividad de defensa: {Fmt(practiceInd.DefenseEffectiveness, "0.0")}%",
            string.Empty,
            "SOLO PARTIDOS",
            $"  Calidad de saque: {Fmt(matchInd.ServeQuality, "0.00")}",
            $"  Promedio de recepcion: {Fmt(matchInd.ReceptionAverage, "0.00")}",
            $"  Eficiencia de ataque: {Fmt(matchInd.AttackEfficiency, "0.000")}",
            $"  Efectividad de defensa: {Fmt(matchInd.DefenseEffectiveness, "0.0")}%",
            string.Empty,
            "ASISTENCIA (ultimos 120 dias)",
            $"  Asistencia: {(attendancePct is null ? "Sin datos" : $"{attendancePct.Value.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture)}%")} | convocatorias: {calledIds.Count}",
            $"  Presentes: {present} | Tardanzas: {late} | Ausencias: {absent} | Con excusa: {excused}",
            string.Empty,
            $"INSIGNIAS OBTENIDAS: {badgeCount}",
            string.Empty,
            "El porcentaje de asistencia = (presentes + tardanzas) / convocatorias sin excusa.",
            "Documento generado desde VoleyApp; uso interno de la academia y la familia."
        };

        var pdf = SimplePdfWriter.Build($"Ficha de progreso - {player.FullName}", lines);
        return Results.File(pdf, "application/pdf", $"ficha-{Slug(player.FullName)}.pdf");
    }

    private static async Task<IResult> ExportFee(
        Guid id, string? format,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        FeeAccounting accounting, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fee = await db.Fees.FirstOrDefaultAsync(f => f.Id == id, ct) ?? throw new ApiException(404, "Cuota no encontrada.");
        var isManager = ac.IsAdmin || (ac.IsCoach && fee.TeamId is not null && await ac.IsStaffOfTeamAsync(fee.TeamId.Value, ct));
        if (!isManager)
        {
            throw new ApiException(403, "Solo el personal autorizado de la cuota puede exportar sus datos.");
        }

        var fmt = (format ?? "xlsx").ToLowerInvariant();
        var today = DateOnly.FromDateTime(clock.UtcNow.UtcDateTime);
        var accounts = await accounting.GetAccountsAsync(fee.Id, today, ct);
        var names = await db.Players.AsNoTracking().ToDictionaryAsync(p => p.Id, p => p.FullName, ct);
        var deliveries = await db.FeeDeliveries.AsNoTracking().Where(d => d.FeeId == fee.Id).OrderBy(d => d.RoundNo).ThenBy(d => d.DeliveredOn).ToListAsync(ct);
        var pot = await accounting.PotBalanceAsync(fee.Id, ct);
        var collected = await accounting.CollectedAsync(fee.Id, ct);

        var charges = accounts.Values
            .SelectMany(a => a.Charges.Select(c => (Player: names.TryGetValue(a.Participant.PlayerId, out var n) ? n : string.Empty, State: c)))
            .OrderBy(x => x.Player).ThenBy(x => x.State.Charge.DueDate).ToList();

        if (fmt == "pdf")
        {
            var lines = new List<string>
            {
                $"Proposito: {fee.Purpose}",
                $"Monto: B/. {fee.Amount:0.00} ({fee.Frequency}) - Estado: {fee.Status} - Metodo de entrega: {fee.DeliveryMethod}",
                $"Recaudado neto: B/. {collected:0.00} - Saldo de la cuota: B/. {pot:0.00} - Gastos/entregas: B/. {collected - pot:0.00}",
                $"Generado: {clock.UtcNow:yyyy-MM-dd HH:mm} UTC - Participantes: {accounts.Count}",
                string.Empty,
                "Estado por participante (participante | periodo | vence | monto | exonerado | pagado | saldo | estado):"
            };
            foreach (var (player, c) in charges)
            {
                lines.Add($"{player} | {c.Charge.PeriodKey} | {c.Charge.DueDate:yyyy-MM-dd} | {c.Charge.Amount:0.00} | {c.ExemptApplied:0.00} | {c.PaidApplied:0.00} | {c.Outstanding:0.00} | {c.Status}");
            }

            lines.Add(string.Empty);
            lines.Add("Entregas de balon:");
            if (deliveries.Count == 0)
            {
                lines.Add("Sin entregas registradas.");
            }

            foreach (var d in deliveries)
            {
                lines.Add($"Ronda {d.RoundNo} | {(names.TryGetValue(d.PlayerId, out var n) ? n : string.Empty)} | B/. {d.UnitCost:0.00} | {d.DeliveredOn:yyyy-MM-dd} | confirmada: {(d.GuardianConfirmedAt != null ? "si" : "no")}");
            }

            var pdf = SimplePdfWriter.Build($"Reporte de cuota - {fee.Name}", lines);
            return Results.File(pdf, "application/pdf", $"cuota-{Slug(fee.Name)}.pdf");
        }

        var summaryRows = new List<object?[]>
        {
            new object?[] { "Cuota", fee.Name },
            new object?[] { "Proposito", fee.Purpose },
            new object?[] { "Monto", fee.Amount },
            new object?[] { "Frecuencia", fee.Frequency.ToString() },
            new object?[] { "Estado", fee.Status.ToString() },
            new object?[] { "Metodo de entrega", fee.DeliveryMethod.ToString() },
            new object?[] { "Recaudado neto", collected },
            new object?[] { "Saldo de la cuota (pagos - compras - devoluciones)", pot },
            new object?[] { "Gastos/entregas", collected - pot },
            new object?[] { "Generado (UTC)", clock.UtcNow.ToString("yyyy-MM-dd HH:mm") }
        };
        var chargeRows = charges.Select(x => new object?[]
            {
                x.Player, x.State.Charge.PeriodKey, x.State.Charge.PeriodStart.ToString("yyyy-MM-dd"), x.State.Charge.DueDate.ToString("yyyy-MM-dd"),
                x.State.Charge.Amount, x.State.ExemptApplied, x.State.PaidApplied, x.State.Outstanding, x.State.Status
            }).ToList();
        var deliveryRows = deliveries.Select(d => new object?[]
            {
                d.RoundNo, names.TryGetValue(d.PlayerId, out var n) ? n : string.Empty, d.UnitCost, d.DeliveredOn.ToString("yyyy-MM-dd"),
                d.GuardianConfirmedAt != null ? "Si" : "No", d.Notes ?? string.Empty
            }).ToList();

        var xlsx = ReportService.Xlsx(
        [
            new ReportService.Sheet("Resumen", ["Campo", "Valor"], summaryRows),
            new ReportService.Sheet("Cargos", ["Participante", "Periodo", "Inicio", "Vence", "Monto", "Exonerado", "Pagado", "Saldo", "Estado"], chargeRows),
            new ReportService.Sheet("Entregas", ["Ronda", "Participante", "Costo", "Fecha", "Confirmada", "Notas"], deliveryRows)
        ]);

        return Results.File(xlsx, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", $"cuota-{Slug(fee.Name)}.xlsx");
    }

    private sealed record StatRow(Fundamental Fundamental, int Rating, DateTimeOffset StartedAt, Guid SessionId, bool IsMatch);

    private static async Task<IResult> ExportPlayerStats(
        Guid playerId, string? format,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var player = await db.Players.AsNoTracking().FirstOrDefaultAsync(p => p.Id == playerId, ct) ?? throw new ApiException(404, "Jugadora no encontrada.");
        if (!await ac.StaffCoversPlayerAsync(playerId, ct))
        {
            throw new ApiException(403, "Solo el personal autorizado de la jugadora puede exportar sus estadísticas.");
        }

        var rawSessions = await (
            from a in db.ActionEntries.AsNoTracking()
            join s in db.Sessions.AsNoTracking() on a.SessionId equals s.Id
            where a.PlayerId == playerId && a.VoidedAt == null
            select new { a.Fundamental, a.Rating, At = s.StartedAt ?? s.ScheduledStart, Id = s.Id }).ToListAsync(ct);
        var rawMatches = await (
            from a in db.ActionEntries.AsNoTracking()
            join m in db.Matches.AsNoTracking() on a.MatchId equals m.Id
            where a.PlayerId == playerId && a.VoidedAt == null
            select new { a.Fundamental, a.Rating, At = m.StartedAt ?? m.ScheduledStart, Id = m.Id }).ToListAsync(ct);
        var rows = rawSessions.Select(x => new StatRow(x.Fundamental, x.Rating, x.At, x.Id, false))
            .Concat(rawMatches.Select(x => new StatRow(x.Fundamental, x.Rating, x.At, x.Id, true)))
            .ToList();
        var practice = rows.Where(r => !r.IsMatch).ToList();
        var match = rows.Where(r => r.IsMatch).ToList();

        StatIndicators Indicators(IEnumerable<StatRow> source) =>
            StatsCalculator.Compute(ActionAggregate.FromActions(source.Select(r => (r.Fundamental, r.Rating))));

        object?[] IndicatorCells(StatIndicators ind) =>
        [
            ind.ServeQuality.Value, ind.ServeQuality.Attempts, ind.ServeAcesPct.Value, ind.ServeAcesPct.Attempts,
            ind.ServeErrorPct.Value, ind.ServeErrorPct.Attempts, ind.ReceptionAverage.Value, ind.ReceptionAverage.Attempts,
            ind.ReceptionPerfectPct.Value, ind.ReceptionPerfectPct.Attempts, ind.AttackEfficiency.Value, ind.AttackEfficiency.Attempts,
            ind.DefenseEffectiveness.Value, ind.DefenseEffectiveness.Attempts
        ];

        var tz = TimeZoneInfo.FindSystemTimeZoneById(ac.AcademyTimezone);
        DateOnly LocalDate(DateTimeOffset instant) => DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(instant, tz).DateTime);
        DateOnly StartOfWeek(DateOnly date) => date.AddDays(-(((int)date.DayOfWeek + 6) % 7));

        var weeklyPractice = practice.GroupBy(r => StartOfWeek(LocalDate(r.StartedAt))).OrderBy(g => g.Key).ToList();
        var weeklyMatch = match.GroupBy(r => StartOfWeek(LocalDate(r.StartedAt))).OrderBy(g => g.Key).ToList();

        var fmt = (format ?? "xlsx").ToLowerInvariant();
        if (fmt == "pdf")
        {
            var lines = new List<string>
            {
                $"Generado: {clock.UtcNow:yyyy-MM-dd HH:mm} UTC - Solo comparacion contra el historial de la jugadora",
                string.Empty,
                "TOTALES - PRACTICAS (valor | intentos n):"
            };
            void AddIndicators(List<string> target, StatIndicators ind)
            {
                target.Add($"  Calidad de saque: {ind.ServeQuality.Value?.ToString("0.00") ?? "Sin datos"} | n={ind.ServeQuality.Attempts}");
                target.Add($"  Puntos directos de saque: {ind.ServeAcesPct.Value?.ToString("0.00") ?? "Sin datos"}% | n={ind.ServeAcesPct.Attempts}");
                target.Add($"  Error de saque: {ind.ServeErrorPct.Value?.ToString("0.00") ?? "Sin datos"}% | n={ind.ServeErrorPct.Attempts}");
                target.Add($"  Promedio de recepcion: {ind.ReceptionAverage.Value?.ToString("0.00") ?? "Sin datos"} | n={ind.ReceptionAverage.Attempts}");
                target.Add($"  Recepcion perfecta: {ind.ReceptionPerfectPct.Value?.ToString("0.00") ?? "Sin datos"}% | n={ind.ReceptionPerfectPct.Attempts}");
                target.Add($"  Eficiencia de ataque: {ind.AttackEfficiency.Value?.ToString("0.0000") ?? "Sin datos"} | n={ind.AttackEfficiency.Attempts}");
                target.Add($"  Efectividad de defensa: {ind.DefenseEffectiveness.Value?.ToString("0.00") ?? "Sin datos"}% | n={ind.DefenseEffectiveness.Attempts}");
            }

            AddIndicators(lines, Indicators(practice));
            lines.Add(string.Empty);
            lines.Add("TOTALES - PARTIDOS:");
            AddIndicators(lines, Indicators(match));
            lines.Add(string.Empty);
            lines.Add("SEMANAS - PRACTICAS (semana | calidad saque n | prom recepcion n | eficiencia ataque n | efectividad defensa n):");
            foreach (var g in weeklyPractice)
            {
                var ind = Indicators(g);
                lines.Add($"  {g.Key:yyyy-MM-dd} | {ind.ServeQuality.Value?.ToString("0.00") ?? "-"} n={ind.ServeQuality.Attempts} | {ind.ReceptionAverage.Value?.ToString("0.00") ?? "-"} n={ind.ReceptionAverage.Attempts} | {ind.AttackEfficiency.Value?.ToString("0.000") ?? "-"} n={ind.AttackEfficiency.Attempts} | {ind.DefenseEffectiveness.Value?.ToString("0.0") ?? "-"} n={ind.DefenseEffectiveness.Attempts}");
            }

            lines.Add(string.Empty);
            lines.Add("SEMANAS - PARTIDOS:");
            foreach (var g in weeklyMatch)
            {
                var ind = Indicators(g);
                lines.Add($"  {g.Key:yyyy-MM-dd} | {ind.ServeQuality.Value?.ToString("0.00") ?? "-"} n={ind.ServeQuality.Attempts} | {ind.ReceptionAverage.Value?.ToString("0.00") ?? "-"} n={ind.ReceptionAverage.Attempts} | {ind.AttackEfficiency.Value?.ToString("0.000") ?? "-"} n={ind.AttackEfficiency.Attempts} | {ind.DefenseEffectiveness.Value?.ToString("0.0") ?? "-"} n={ind.DefenseEffectiveness.Attempts}");
            }

            var pdf = SimplePdfWriter.Build($"Estadisticas - {player.FullName}", lines);
            return Results.File(pdf, "application/pdf", $"estadisticas-{Slug(player.FullName)}.pdf");
        }

        var totalsRows = new List<object?[]>
        {
            new object?[] { "Practicas", "Calidad saque", Indicators(practice).ServeQuality.Value, Indicators(practice).ServeQuality.Attempts },
            new object?[] { "Partidos", "Calidad saque", Indicators(match).ServeQuality.Value, Indicators(match).ServeQuality.Attempts }
        };
        var headers = new List<string> { "Semana", "Sesiones" };
        headers.AddRange(IndicatorColumns);

        object?[] WeeklyRow(IGrouping<DateOnly, StatRow> g)
        {
            var ind = Indicators(g);
            var cells = new List<object?> { g.Key.ToString("yyyy-MM-dd"), g.Select(r => r.SessionId).Distinct().Count() };
            cells.AddRange(IndicatorCells(ind));
            return cells.ToArray();
        }

        var weeklyPracticeRows = weeklyPractice.Select(WeeklyRow).ToList();
        var weeklyMatchRows = weeklyMatch.Select(WeeklyRow).ToList();

        var summaryRows = new List<object?[]>();
        void AddSummary(string type, StatIndicators ind)
        {
            summaryRows.Add([type, "Calidad de saque", ind.ServeQuality.Value, ind.ServeQuality.Attempts]);
            summaryRows.Add([type, "Puntos directos de saque (%)", ind.ServeAcesPct.Value, ind.ServeAcesPct.Attempts]);
            summaryRows.Add([type, "Error de saque (%)", ind.ServeErrorPct.Value, ind.ServeErrorPct.Attempts]);
            summaryRows.Add([type, "Promedio de recepcion", ind.ReceptionAverage.Value, ind.ReceptionAverage.Attempts]);
            summaryRows.Add([type, "Recepcion perfecta (%)", ind.ReceptionPerfectPct.Value, ind.ReceptionPerfectPct.Attempts]);
            summaryRows.Add([type, "Eficiencia de ataque", ind.AttackEfficiency.Value, ind.AttackEfficiency.Attempts]);
            summaryRows.Add([type, "Efectividad de defensa (%)", ind.DefenseEffectiveness.Value, ind.DefenseEffectiveness.Attempts]);
        }

        AddSummary("Practicas", Indicators(practice));
        AddSummary("Partidos", Indicators(match));

        var xlsx = ReportService.Xlsx(
        [
            new ReportService.Sheet("Totales", ["Tipo", "Indicador", "Valor", "Intentos (n)"], summaryRows),
            new ReportService.Sheet("Semanal practicas", headers.ToArray(), weeklyPracticeRows),
            new ReportService.Sheet("Semanal partidos", headers.ToArray(), weeklyMatchRows)
        ]);
        return Results.File(xlsx, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", $"estadisticas-{Slug(player.FullName)}.xlsx");
    }

    private static string Slug(string value)
    {
        var sb = new StringBuilder();
        foreach (var ch in value.Trim())
        {
            sb.Append(char.IsLetterOrDigit(ch) ? char.ToLowerInvariant(ch) : '-');
        }

        return sb.ToString().Trim('-');
    }
}
