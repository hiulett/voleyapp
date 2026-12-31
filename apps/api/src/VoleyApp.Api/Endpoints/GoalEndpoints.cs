using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Progress;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateGoalRequest(
    string MetricCode,
    Guid? PhysicalTestDefinitionId,
    decimal? BaselineValue,
    decimal TargetValue,
    DateOnly? StartDate,
    DateOnly DueDate,
    string? Notes);

public sealed record UpdateGoalRequest(decimal TargetValue, DateOnly DueDate, string? Notes);

public sealed record GoalDto(
    Guid Id,
    Guid PlayerId,
    string MetricCode,
    Guid? PhysicalTestDefinitionId,
    decimal BaselineValue,
    decimal TargetValue,
    string Direction,
    DateOnly StartDate,
    DateOnly DueDate,
    string Status,
    string EffectiveStatus,
    decimal? CurrentValue,
    decimal? ProgressPercent,
    bool Achieved,
    bool HasData,
    DateTimeOffset? AchievedAt,
    string? Notes,
    long Version);

public static class GoalEndpoints
{
    public static void MapGoalEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/v1/players/{playerId:guid}/goals", List).WithTags("Goals").RequireAuthorization();
        app.MapPost("/api/v1/players/{playerId:guid}/goals", Create).WithTags("Goals").RequireAuthorization();
        app.MapPatch("/api/v1/players/{playerId:guid}/goals/{goalId:guid}", Update).WithTags("Goals").RequireAuthorization();
        app.MapPost("/api/v1/players/{playerId:guid}/goals/{goalId:guid}/cancel", Cancel).WithTags("Goals").RequireAuthorization();
    }

    internal static GoalDto ToDto(PlayerGoal goal, GoalProgress progress)
    {
        var effective = goal.Status == PlayerGoalStatus.Cancelled ? PlayerGoalStatus.Cancelled : progress.EffectiveStatus;
        return new GoalDto(
            goal.Id, goal.PlayerId, goal.MetricCode, goal.PhysicalTestDefinitionId, goal.BaselineValue, goal.TargetValue,
            goal.Direction.ToString(), goal.StartDate, goal.DueDate, goal.Status.ToString(), effective.ToString(),
            progress.CurrentValue, progress.ProgressPercent, progress.Achieved, progress.CurrentValue is not null,
            goal.AchievedAt, goal.Notes, goal.Version);
    }

    private static async Task<Player> RequireVisiblePlayerAsync(VoleyDbContext db, AcademyContext ac, Guid playerId, CancellationToken ct)
    {
        var player = await db.Players.FirstOrDefaultAsync(p => p.Id == playerId, ct)
            ?? throw new ApiException(404, "Jugadora no encontrada.");
        var allowed = await ac.StaffCoversPlayerAsync(playerId, ct)
                      || await ac.IsGuardianOfAsync(playerId, ct)
                      || await ac.IsSelfPlayerAsync(playerId, ct);
        if (!allowed)
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        return player;
    }

    private static async Task RequireGoalManagerAsync(VoleyDbContext db, AcademyContext ac, Guid playerId, CancellationToken ct)
    {
        if (!await db.Players.AnyAsync(p => p.Id == playerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var allowed = ac.IsAdmin || (ac.IsCoach && await ac.StaffCoversPlayerAsync(playerId, ct));
        if (!allowed)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador de la jugadora pueden gestionar sus metas.");
        }
    }

    private static async Task<IResult> List(
        Guid playerId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        GoalEvaluator evaluator, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireVisiblePlayerAsync(db, ac, playerId, ct);

        var goals = await db.PlayerGoals.AsNoTracking()
            .Where(g => g.PlayerId == playerId && g.Status != PlayerGoalStatus.Cancelled)
            .OrderBy(g => g.Status == PlayerGoalStatus.Active ? 0 : 1).ThenBy(g => g.DueDate)
            .ToListAsync(ct);

        var result = new List<GoalDto>(goals.Count);
        foreach (var goal in goals)
        {
            result.Add(ToDto(goal, await evaluator.EvaluateAsync(goal, ct)));
        }

        return Results.Ok(result);
    }

    private static async Task<IResult> Create(
        Guid playerId,
        CreateGoalRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        GoalEvaluator evaluator, PlayerMetrics metrics, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireGoalManagerAsync(db, ac, playerId, ct);

        var code = (req.MetricCode ?? string.Empty).Trim().ToLowerInvariant();
        if (!MetricCodes.IsActionOrAttendance(code) && code != MetricCodes.PhysicalTest)
        {
            throw new ApiException(400, "Indicador inválido. Use serve_quality, serve_aces_pct, serve_error_pct, reception_avg, reception_perfect_pct, attack_efficiency, defense_effectiveness, attendance_pct o physical_test.");
        }

        Guid? physicalTestDefinitionId = null;
        if (code == MetricCodes.PhysicalTest)
        {
            if (req.PhysicalTestDefinitionId is null || !await db.PhysicalTestDefinitions.AnyAsync(d => d.Id == req.PhysicalTestDefinitionId, ct))
            {
                throw new ApiException(400, "La meta de prueba física requiere una definición de prueba válida de la academia.");
            }

            physicalTestDefinitionId = req.PhysicalTestDefinitionId;
        }

        var today = DateOnly.FromDateTime(clock.UtcNow.UtcDateTime);
        var startDate = req.StartDate ?? today;
        var dueDate = req.DueDate;

        decimal baseline;
        if (req.BaselineValue is not null)
        {
            baseline = req.BaselineValue.Value;
        }
        else
        {
            // Si no se indica valor inicial, se calcula el actual con los datos disponibles (o se pide manualmente).
            var from = new DateTimeOffset(startDate.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
            var to = new DateTimeOffset(dueDate.AddDays(1).ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
            decimal? current;
            if (code == MetricCodes.AttendancePct)
            {
                current = (await metrics.AttendanceAsync(playerId, from, to, ct)).Percent;
            }
            else if (code == MetricCodes.PhysicalTest)
            {
                current = await metrics.LatestPhysicalTestAsync(playerId, physicalTestDefinitionId!.Value, startDate, dueDate, ct);
            }
            else
            {
                current = (await metrics.ActionMetricAsync(playerId, code, from, to, ct)).Value;
            }

            if (current is null)
            {
                throw new ApiException(400, "No hay datos suficientes para calcular el valor inicial; indícalo manualmente en baselineValue.");
            }

            baseline = Math.Round(current.Value, 4);
        }

        PlayerGoal goal;
        try
        {
            goal = PlayerGoal.Create(
                ac.AcademyId, playerId, code, physicalTestDefinitionId, baseline, req.TargetValue,
                req.TargetValue >= baseline ? MetricDirection.HigherBetter : MetricDirection.LowerBetter,
                startDate, dueDate, req.Notes, ac.UserId, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la meta inválidos.", ex.Message);
        }

        db.PlayerGoals.Add(goal);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "goal.created", "player_goal", goal.Id.ToString(),
            after: new { goal.PlayerId, goal.MetricCode, goal.BaselineValue, goal.TargetValue, goal.DueDate },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        var progress = await evaluator.EvaluateAsync(goal, ct);
        return Results.Created($"/api/v1/players/{playerId}/goals/{goal.Id}", ToDto(goal, progress));
    }

    private static async Task<IResult> Update(
        Guid playerId,
        Guid goalId,
        UpdateGoalRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        GoalEvaluator evaluator, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireGoalManagerAsync(db, ac, playerId, ct);

        var goal = await db.PlayerGoals.FirstOrDefaultAsync(g => g.Id == goalId && g.PlayerId == playerId, ct)
            ?? throw new ApiException(404, "Meta no encontrada.");
        if (goal.Status == PlayerGoalStatus.Cancelled)
        {
            throw new ApiException(409, "La meta está cancelada.");
        }

        var before = new { goal.TargetValue, goal.DueDate };
        try
        {
            goal.Update(req.TargetValue, req.DueDate, req.Notes, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la meta inválidos.", ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "goal.updated", "player_goal", goal.Id.ToString(),
            before: before, after: new { goal.TargetValue, goal.DueDate }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(ToDto(goal, await evaluator.EvaluateAsync(goal, ct)));
    }

    private static async Task<IResult> Cancel(
        Guid playerId,
        Guid goalId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        GoalEvaluator evaluator, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireGoalManagerAsync(db, ac, playerId, ct);

        var goal = await db.PlayerGoals.FirstOrDefaultAsync(g => g.Id == goalId && g.PlayerId == playerId, ct)
            ?? throw new ApiException(404, "Meta no encontrada.");
        if (goal.Status == PlayerGoalStatus.Cancelled)
        {
            throw new ApiException(409, "La meta ya está cancelada.");
        }

        goal.Cancel(clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "goal.cancelled", "player_goal", goal.Id.ToString(),
            after: new { goal.PlayerId }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(ToDto(goal, await evaluator.EvaluateAsync(goal, ct)));
    }
}
