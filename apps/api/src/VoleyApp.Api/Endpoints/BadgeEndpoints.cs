using System.Security.Claims;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Progress;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateBadgeRequest(string Code, string Name, string Description, string Icon, string RuleType, string RuleJson);

public sealed record BadgeDefinitionDto(
    Guid Id, Guid? AcademyId, string Code, string Name, string Description, string Icon, string RuleType, string RuleJson, bool IsActive, bool IsSystem);

public sealed record PlayerBadgeDto(
    Guid Id, Guid BadgeDefinitionId, string Code, string Name, string Description, string Icon, DateTimeOffset AwardedAt, string Reason, string? EvidenceJson, bool AwardedManually);

public sealed record AwardBadgeRequest(Guid PlayerId, string Reason);

public static class BadgeEndpoints
{
    public static void MapBadgeEndpoints(this IEndpointRouteBuilder app)
    {
        var badges = app.MapGroup("/api/v1/badges").WithTags("Badges").RequireAuthorization();
        badges.MapGet("", ListDefinitions);
        badges.MapPost("", CreateDefinition);
        badges.MapPost("/evaluate", Evaluate);
        badges.MapPost("/{badgeDefinitionId:guid}/award", AwardManual);
        app.MapGet("/api/v1/players/{playerId:guid}/badges", ListPlayerBadges).WithTags("Badges").RequireAuthorization();
    }

    private static async Task<IResult> ListDefinitions(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var items = await db.BadgeDefinitions.AsNoTracking()
            .OrderByDescending(d => d.AcademyId == null).ThenBy(d => d.Name)
            .Select(d => new BadgeDefinitionDto(d.Id, d.AcademyId, d.Code, d.Name, d.Description, d.Icon, d.RuleType.ToString(), d.RuleJson, d.IsActive, d.AcademyId == null))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreateDefinition(
        CreateBadgeRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        if (string.IsNullOrWhiteSpace(req.Code) || string.IsNullOrWhiteSpace(req.Name))
        {
            throw new ApiException(400, "La insignia requiere código y nombre.");
        }

        if (!Enum.TryParse<BadgeRuleType>(req.RuleType, ignoreCase: true, out var ruleType))
        {
            throw new ApiException(400, "Tipo de regla inválido. Use MetricThreshold, Streak, Improvement, Attendance o Manual.");
        }

        var code = req.Code.Trim().ToLowerInvariant();
        if (await db.BadgeDefinitions.AnyAsync(d => d.Code == code && (d.AcademyId == null || d.AcademyId == ac.AcademyId), ct))
        {
            throw new ApiException(409, "Ya existe una insignia con ese código.");
        }

        var ruleJson = string.IsNullOrWhiteSpace(req.RuleJson) ? "{}" : req.RuleJson;
        try
        {
            using var doc = JsonDocument.Parse(ruleJson);
            if (doc.RootElement.ValueKind != JsonValueKind.Object)
            {
                throw new ApiException(400, "ruleJson debe ser un objeto JSON.");
            }
        }
        catch (JsonException)
        {
            throw new ApiException(400, "ruleJson no es un JSON válido.");
        }

        BadgeDefinition definition;
        try
        {
            definition = BadgeDefinition.Create(ac.AcademyId, code, req.Name, req.Description, req.Icon, ruleType, ruleJson, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la insignia inválidos.", ex.Message);
        }

        db.BadgeDefinitions.Add(definition);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "badge_definition.created", "badge_definition", definition.Id.ToString(),
            after: new { definition.Code, definition.Name, RuleType = ruleType.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created(
            $"/api/v1/badges/{definition.Id}",
            new BadgeDefinitionDto(definition.Id, definition.AcademyId, definition.Code, definition.Name, definition.Description, definition.Icon, definition.RuleType.ToString(), definition.RuleJson, definition.IsActive, false));
    }

    private static async Task<IResult> ListPlayerBadges(
        Guid playerId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        if (!await db.Players.AnyAsync(p => p.Id == playerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var allowed = await ac.StaffCoversPlayerAsync(playerId, ct) || await ac.IsGuardianOfAsync(playerId, ct) || await ac.IsSelfPlayerAsync(playerId, ct);
        if (!allowed)
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var items = await (
            from pb in db.PlayerBadges.AsNoTracking()
            join d in db.BadgeDefinitions.AsNoTracking() on pb.BadgeDefinitionId equals d.Id
            where pb.PlayerId == playerId
            orderby pb.AwardedAt descending
            select new PlayerBadgeDto(pb.Id, d.Id, d.Code, d.Name, d.Description, d.Icon, pb.AwardedAt, pb.Reason, pb.EvidenceJson, pb.AwardedByUserId != null)).ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> Evaluate(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        GoalEvaluator goalEvaluator, BadgeEvaluator badgeEvaluator, INotificationService notifications,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsCoach)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador pueden evaluar metas e insignias.");
        }

        // 1) Metas de jugadora: marca alcanzadas/vencidas y notifica las recién logradas.
        var achieved = await goalEvaluator.RefreshAcademyGoalsAsync(ct);
        if (achieved.Count > 0)
        {
            var names = await db.Players.AsNoTracking()
                .Where(p => achieved.Select(g => g.PlayerId).Contains(p.Id))
                .ToDictionaryAsync(p => p.Id, p => p.FullName, ct);
            foreach (var goal in achieved)
            {
                var playerName = names.TryGetValue(goal.PlayerId, out var n) ? n : "Una jugadora";
                await notifications.NotifyPlayerAsync(
                    ac.AcademyId, goal.PlayerId, "goal_achieved", "¡Meta lograda!",
                    $"{playerName} alcanzó su meta de {goal.MetricCode.Replace('_', ' ')} (objetivo {goal.TargetValue:0.##}).",
                    JsonSerializer.Serialize(new { goalId = goal.Id, goal.MetricCode }),
                    dedupeKey: $"goal-achieved:{goal.Id}", cancellationToken: ct);
            }
        }

        // 2) Insignias automáticas (el evaluador notifica cada insignia nueva).
        var badges = await badgeEvaluator.EvaluateAcademyAsync(ac.AcademyId, ct);

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "progress.evaluated", "academy", ac.AcademyId.ToString(),
            after: new { GoalsAchieved = achieved.Count, BadgesAwarded = badges.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(new
        {
            goalsAchieved = achieved.Count,
            badgesAwarded = badges.Count,
            goals = achieved.Select(g => new { g.Id, g.PlayerId, g.MetricCode, g.TargetValue, g.AchievedAt }),
            badges = badges.Select(b => new { b.Id, b.PlayerId, b.BadgeDefinitionId, b.Reason, b.AwardedAt })
        });
    }

    private static async Task<IResult> AwardManual(
        Guid badgeDefinitionId,
        AwardBadgeRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        INotificationService notifications, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        var definition = await db.BadgeDefinitions.FirstOrDefaultAsync(d => d.Id == badgeDefinitionId && d.IsActive, ct)
            ?? throw new ApiException(404, "Insignia no encontrada o inactiva.");
        if (definition.RuleType != BadgeRuleType.Manual)
        {
            throw new ApiException(400, "Solo las insignias manuales se otorgan desde aquí; las automáticas las calcula el servidor.");
        }

        if (!await db.Players.AnyAsync(p => p.Id == req.PlayerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var allowed = ac.IsAdmin || (ac.IsCoach && await ac.StaffCoversPlayerAsync(req.PlayerId, ct));
        if (!allowed)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador de la jugadora pueden otorgar insignias.");
        }

        if (await db.PlayerBadges.AnyAsync(b => b.PlayerId == req.PlayerId && b.BadgeDefinitionId == definition.Id, ct))
        {
            throw new ApiException(409, "La jugadora ya tiene esa insignia.");
        }

        PlayerBadge badge;
        try
        {
            badge = PlayerBadge.Award(ac.AcademyId, req.PlayerId, definition.Id, null, req.Reason, ac.UserId, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos inválidos.", ex.Message);
        }

        db.PlayerBadges.Add(badge);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "badge.awarded_manual", "player_badge", badge.Id.ToString(),
            after: new { badge.PlayerId, definition.Code, badge.Reason },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        await notifications.NotifyPlayerAsync(
            ac.AcademyId, req.PlayerId, "badge_awarded", $"¡Nueva insignia: {definition.Name}!", badge.Reason,
            JsonSerializer.Serialize(new { badgeId = badge.Id, code = definition.Code }),
            dedupeKey: $"badge:{badge.Id}", cancellationToken: ct);

        return Results.Created(
            $"/api/v1/players/{req.PlayerId}/badges/{badge.Id}",
            new PlayerBadgeDto(badge.Id, definition.Id, definition.Code, definition.Name, definition.Description, definition.Icon, badge.AwardedAt, badge.Reason, badge.EvidenceJson, true));
    }
}
