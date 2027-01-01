using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record DrillDto(Guid Id, string Name, string? Description, string Category, string? Focus, int DurationSeconds, int RestSeconds, int Sets, string? Repetitions, int? PlayersNeeded, bool IsActive);
public sealed record DrillRequest(string Name, string? Description, string? Category, string? Focus, int DurationSeconds, int RestSeconds, int Sets, string? Repetitions, int? PlayersNeeded);
public sealed record PlanItemInput(Guid? DrillId, string Name, string? Description, int DurationSeconds, int RestSeconds, int Sets);
public sealed record TrainingPlanRequest(Guid? TeamId, string Name, string Activity, string? Description, int? TargetMinutes, Guid? ChallengeDefinitionId, PlanItemInput[] Items);
public sealed record TrainingPlanItemDto(Guid Id, Guid? DrillId, string Name, string? Description, int DurationSeconds, int RestSeconds, int Sets, int SortOrder);
public sealed record TrainingPlanSummaryDto(Guid Id, Guid? TeamId, string Name, string Activity, string? Description, int? TargetMinutes, Guid? ChallengeDefinitionId, int TotalSeconds, int ItemCount, bool IsActive);
public sealed record TrainingPlanDto(Guid Id, Guid? TeamId, string Name, string Activity, string? Description, int? TargetMinutes, Guid? ChallengeDefinitionId, int TotalSeconds, int ItemCount, TrainingPlanItemDto[] Items);
public sealed record PlanItemDto(Guid Id, Guid? DrillId, string Name, string? Description, int DurationSeconds, int RestSeconds, int Sets, int SortOrder, string Status, DateTimeOffset? StartedAt, DateTimeOffset? CompletedAt, int? ElapsedSeconds);
public sealed record SessionPlanDto(Guid SessionId, int TotalSeconds, PlanItemDto[] Items);
public sealed record SaveSessionPlanRequest(PlanItemInput[] Items);
public sealed record PlanRunInput(Guid ItemId, string Status, DateTimeOffset? StartedAt, DateTimeOffset? CompletedAt, int? ElapsedSeconds);
public sealed record SavePlanRunRequest(PlanRunInput[] Items);

/// <summary>
/// Planificador de entrenamientos: biblioteca de ejercicios (drills), plantillas de plan reutilizables
/// (por actividad: entrenamiento, práctica libre, individual, partido o reto medible) y el plan de cada sesión
/// con su estado de ejecución (temporizador de trabajo y descanso).
/// </summary>
public static class PlanningEndpoints
{
    public static void MapPlanningEndpoints(this IEndpointRouteBuilder app)
    {
        var drills = app.MapGroup("/api/v1/drills").WithTags("Planning").RequireAuthorization();
        drills.MapGet("", ListDrills);
        drills.MapPost("", CreateDrill);
        drills.MapPatch("/{id:guid}", UpdateDrill);
        drills.MapDelete("/{id:guid}", DeactivateDrill);

        var plans = app.MapGroup("/api/v1/training-plans").WithTags("Planning").RequireAuthorization();
        plans.MapGet("", ListPlans);
        plans.MapGet("/{id:guid}", GetPlan);
        plans.MapPost("", CreatePlan);
        plans.MapPatch("/{id:guid}", UpdatePlan);
        plans.MapDelete("/{id:guid}", DeactivatePlan);
        plans.MapPost("/{id:guid}/duplicate", DuplicatePlan);

        var sessionPlan = app.MapGroup("/api/v1/sessions/{sessionId:guid}/plan").WithTags("Planning").RequireAuthorization();
        sessionPlan.MapGet("", GetSessionPlan);
        sessionPlan.MapPut("", SaveSessionPlan);
        sessionPlan.MapPost("/run", SavePlanRun);
    }

    // ------------------------------------------------------------------ ejercicios (biblioteca)

    private static DrillDto ToDto(Drill d) => new(d.Id, d.Name, d.Description, d.Category, d.Focus, d.DurationSeconds, d.RestSeconds, d.Sets, d.Repetitions, d.PlayersNeeded, d.IsActive);

    private static void RequirePlanner(AcademyContext ac)
    {
        if (!ac.IsAdmin && !ac.IsCoach)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador pueden gestionar la planificación.");
        }
    }

    private static async Task RequireTeamAccessAsync(VoleyDbContext db, AcademyContext ac, Guid? teamId, bool mustBeCoach, CancellationToken ct)
    {
        if (mustBeCoach)
        {
            RequirePlanner(ac);
        }
        else if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede ver la planificación.");
        }

        if (teamId is null)
        {
            return;
        }

        if (!await db.Teams.AnyAsync(t => t.Id == teamId, ct))
        {
            throw new ApiException(400, "Equipo no encontrado en la academia.");
        }

        if (!ac.IsAdmin && !mustBeCoach && !await ac.IsStaffOfTeamAsync(teamId.Value, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        if (!ac.IsAdmin && mustBeCoach && !await ac.IsStaffOfTeamAsync(teamId.Value, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }
    }

    private static async Task<IResult> ListDrills(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede ver los ejercicios.");
        }

        var items = await db.Drills.AsNoTracking()
            .Where(d => d.IsActive)
            .OrderBy(d => d.Category).ThenBy(d => d.Name)
            .ToListAsync(ct);
        return Results.Ok(items.Select(ToDto).ToArray());
    }

    private static async Task<IResult> CreateDrill(
        DrillRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        RequirePlanner(ac);

        Drill drill;
        try
        {
            drill = Drill.Create(ac.AcademyId, req.Name, req.Description, req.Category, req.Focus, req.DurationSeconds, req.RestSeconds, req.Sets, req.Repetitions, req.PlayersNeeded, ac.UserId, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del ejercicio inválidos.", ex.Message);
        }

        db.Drills.Add(drill);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/drills/{drill.Id}", ToDto(drill));
    }

    private static async Task<IResult> UpdateDrill(
        Guid id,
        DrillRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        RequirePlanner(ac);
        var drill = await db.Drills.FirstOrDefaultAsync(d => d.Id == id && d.IsActive, ct)
            ?? throw new ApiException(404, "Ejercicio no encontrado.");
        try
        {
            drill.Update(req.Name, req.Description, req.Category, req.Focus, req.DurationSeconds, req.RestSeconds, req.Sets, req.Repetitions, req.PlayersNeeded, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del ejercicio inválidos.", ex.Message);
        }

        await db.SaveChangesAsync(ct);
        return Results.Ok(ToDto(drill));
    }

    private static async Task<IResult> DeactivateDrill(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        RequirePlanner(ac);
        var drill = await db.Drills.FirstOrDefaultAsync(d => d.Id == id && d.IsActive, ct)
            ?? throw new ApiException(404, "Ejercicio no encontrado.");
        drill.Deactivate(clock.UtcNow);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    // ------------------------------------------------------------------ planes (plantillas)

    private static TrainingPlanSummaryDto ToSummary(TrainingPlan p, List<TrainingPlanItem> items) => new(
        p.Id, p.TeamId, p.Name, p.Activity.ToString(), p.Description, p.TargetMinutes, p.ChallengeDefinitionId,
        items.Sum(i => i.DurationSeconds), items.Count, p.IsActive);

    private static TrainingPlanDto ToDto(TrainingPlan p, List<TrainingPlanItem> items) => new(
        p.Id, p.TeamId, p.Name, p.Activity.ToString(), p.Description, p.TargetMinutes, p.ChallengeDefinitionId,
        items.Sum(i => i.DurationSeconds), items.Count,
        items.OrderBy(i => i.SortOrder).Select(i => new TrainingPlanItemDto(i.Id, i.DrillId, i.Name, i.Description, i.DurationSeconds, i.RestSeconds, i.Sets, i.SortOrder)).ToArray());

    private static async Task<TrainingPlan> LoadPlanAsync(VoleyDbContext db, AcademyContext ac, Guid id, CancellationToken ct)
    {
        var plan = await db.TrainingPlans.FirstOrDefaultAsync(p => p.Id == id && p.IsActive, ct)
            ?? throw new ApiException(404, "Plan no encontrado.");
        if (plan.TeamId is not null && !ac.IsAdmin && !await ac.IsStaffOfTeamAsync(plan.TeamId.Value, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este plan.");
        }

        return plan;
    }

    private static async Task<IResult> ListPlans(
        Guid? teamId, string? activity,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "Solo el personal de cancha puede ver los planes.");
        }

        var query = db.TrainingPlans.AsNoTracking().Where(p => p.IsActive);
        if (!ac.IsAdmin)
        {
            var teamIds = await ac.GetStaffTeamIdsAsync(ct);
            query = query.Where(p => p.TeamId == null || teamIds.Contains(p.TeamId.Value));
        }

        if (teamId is not null)
        {
            query = query.Where(p => p.TeamId == teamId || p.TeamId == null);
        }

        if (!string.IsNullOrWhiteSpace(activity))
        {
            if (!Enum.TryParse<PlanActivity>(activity, ignoreCase: true, out var parsedActivity))
            {
                throw new ApiException(400, "Actividad inválida. Use Training, PracticeFree, Individual, Match o MeasurableChallenge.");
            }

            query = query.Where(p => p.Activity == parsedActivity);
        }

        var plans = await query.OrderBy(p => p.Activity).ThenBy(p => p.Name).ToListAsync(ct);
        var planIds = plans.Select(p => p.Id).ToList();
        var items = await db.TrainingPlanItems.AsNoTracking().Where(i => planIds.Contains(i.PlanId)).ToListAsync(ct);
        var result = plans.Select(p => ToSummary(p, items.Where(i => i.PlanId == p.Id).ToList())).ToArray();
        return Results.Ok(result);
    }

    private static async Task<IResult> GetPlan(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var plan = await LoadPlanAsync(db, ac, id, ct);
        var items = await db.TrainingPlanItems.AsNoTracking().Where(i => i.PlanId == plan.Id).OrderBy(i => i.SortOrder).ToListAsync(ct);
        return Results.Ok(ToDto(plan, items));
    }

    private static async Task<List<TrainingPlanItem>> BuildPlanItemsAsync(VoleyDbContext db, AcademyContext ac, Guid planId, PlanItemInput[] inputs, DateTimeOffset now, CancellationToken ct)
    {
        if (inputs.Length > 60)
        {
            throw new ApiException(400, "El plan admite como máximo 60 ejercicios.");
        }

        var drillIds = inputs.Where(i => i.DrillId is not null).Select(i => i.DrillId!.Value).Distinct().ToList();
        if (drillIds.Count > 0)
        {
            var existing = await db.Drills.AsNoTracking().Where(d => drillIds.Contains(d.Id) && d.AcademyId == ac.AcademyId).Select(d => d.Id).ToListAsync(ct);
            if (existing.Count != drillIds.Count)
            {
                throw new ApiException(400, "Algún ejercicio de la biblioteca no existe en la academia.");
            }
        }

        var items = new List<TrainingPlanItem>();
        try
        {
            for (var i = 0; i < inputs.Length; i++)
            {
                var input = inputs[i];
                items.Add(TrainingPlanItem.Create(ac.AcademyId, planId, input.DrillId, input.Name, input.Description, input.DurationSeconds, input.RestSeconds, input.Sets, i, now));
            }
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del plan inválidos.", ex.Message);
        }

        return items;
    }

    private static async Task<PlanActivity> ParseActivityAsync(string? activity)
    {
        await Task.CompletedTask;
        if (!Enum.TryParse<PlanActivity>(activity, ignoreCase: true, out var parsed) || !Enum.IsDefined(parsed))
        {
            throw new ApiException(400, "Actividad inválida. Use Training, PracticeFree, Individual, Match o MeasurableChallenge.");
        }

        return parsed;
    }

    private static async Task<IResult> CreatePlan(
        TrainingPlanRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireTeamAccessAsync(db, ac, req.TeamId, mustBeCoach: true, ct);
        var activity = await ParseActivityAsync(req.Activity);
        if (activity == PlanActivity.MeasurableChallenge && req.ChallengeDefinitionId is not null
            && !await db.ChallengeDefinitions.AnyAsync(c => c.Id == req.ChallengeDefinitionId && c.IsActive && c.AcademyId == ac.AcademyId, ct))
        {
            throw new ApiException(400, "La definición del reto no existe o está inactiva.");
        }

        var now = clock.UtcNow;
        TrainingPlan plan;
        try
        {
            plan = TrainingPlan.Create(ac.AcademyId, req.TeamId, req.Name, activity, req.Description, req.TargetMinutes, req.ChallengeDefinitionId, ac.UserId, now);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del plan inválidos.", ex.Message);
        }

        await using var tx = await db.Database.BeginTransactionAsync(ct);
        db.TrainingPlans.Add(plan);
        var items = await BuildPlanItemsAsync(db, ac, plan.Id, req.Items ?? [], now, ct);
        db.TrainingPlanItems.AddRange(items);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "plan.created", "training_plan", plan.Id.ToString(),
            after: new { plan.Name, Activity = activity.ToString(), Items = items.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        return Results.Created($"/api/v1/training-plans/{plan.Id}", ToDto(plan, items));
    }

    private static async Task<IResult> UpdatePlan(
        Guid id,
        TrainingPlanRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var plan = await LoadPlanAsync(db, ac, id, ct);
        await RequireTeamAccessAsync(db, ac, req.TeamId, mustBeCoach: true, ct);
        var activity = await ParseActivityAsync(req.Activity);
        if (activity == PlanActivity.MeasurableChallenge && req.ChallengeDefinitionId is not null
            && !await db.ChallengeDefinitions.AnyAsync(c => c.Id == req.ChallengeDefinitionId && c.IsActive && c.AcademyId == ac.AcademyId, ct))
        {
            throw new ApiException(400, "La definición del reto no existe o está inactiva.");
        }

        var now = clock.UtcNow;
        try
        {
            plan.Update(req.TeamId, req.Name, activity, req.Description, req.TargetMinutes, req.ChallengeDefinitionId, now);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del plan inválidos.", ex.Message);
        }

        var items = await BuildPlanItemsAsync(db, ac, plan.Id, req.Items ?? [], now, ct);
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        await db.TrainingPlanItems.Where(i => i.PlanId == plan.Id).ExecuteDeleteAsync(ct);
        db.TrainingPlanItems.AddRange(items);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "plan.updated", "training_plan", plan.Id.ToString(),
            after: new { plan.Name, Activity = activity.ToString(), Items = items.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        return Results.Ok(ToDto(plan, items));
    }

    private static async Task<IResult> DeactivatePlan(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var plan = await LoadPlanAsync(db, ac, id, ct);
        RequirePlanner(ac);
        plan.Deactivate(clock.UtcNow);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    private static async Task<IResult> DuplicatePlan(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var source = await LoadPlanAsync(db, ac, id, ct);
        RequirePlanner(ac);
        var sourceItems = await db.TrainingPlanItems.AsNoTracking().Where(i => i.PlanId == source.Id).OrderBy(i => i.SortOrder).ToListAsync(ct);

        var now = clock.UtcNow;
        var copy = TrainingPlan.Create(ac.AcademyId, source.TeamId, $"{source.Name} (copia)", source.Activity, source.Description, source.TargetMinutes, source.ChallengeDefinitionId, ac.UserId, now);
        await using var tx = await db.Database.BeginTransactionAsync(ct);
        db.TrainingPlans.Add(copy);
        var items = sourceItems.Select((i, index) => TrainingPlanItem.Create(ac.AcademyId, copy.Id, i.DrillId, i.Name, i.Description, i.DurationSeconds, i.RestSeconds, i.Sets, index, now)).ToList();
        db.TrainingPlanItems.AddRange(items);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);
        return Results.Created($"/api/v1/training-plans/{copy.Id}", ToDto(copy, items));
    }

    // ------------------------------------------------------------------ plan de la sesión (ejecución)

    private static async Task<Session> LoadSessionForStaffAsync(VoleyDbContext db, AcademyContext ac, Guid sessionId, CancellationToken ct)
    {
        var session = await db.Sessions.FirstOrDefaultAsync(s => s.Id == sessionId, ct)
            ?? throw new ApiException(404, "Sesión no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(session.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        return session;
    }

    private static async Task<SessionPlanDto> BuildSessionPlanAsync(VoleyDbContext db, Guid sessionId, CancellationToken ct)
    {
        var items = await db.SessionPlanItems.AsNoTracking()
            .Where(i => i.SessionId == sessionId)
            .OrderBy(i => i.SortOrder)
            .ToListAsync(ct);
        return new SessionPlanDto(
            sessionId,
            items.Sum(i => i.DurationSeconds),
            items.Select(i => new PlanItemDto(i.Id, i.DrillId, i.Name, i.Description, i.DurationSeconds, i.RestSeconds, i.Sets, i.SortOrder, i.Status.ToString(), i.StartedAt, i.CompletedAt, i.ElapsedSeconds)).ToArray());
    }

    private static async Task<IResult> GetSessionPlan(
        Guid sessionId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await LoadSessionForStaffAsync(db, ac, sessionId, ct);
        return Results.Ok(await BuildSessionPlanAsync(db, sessionId, ct));
    }

    private static async Task<IResult> SaveSessionPlan(
        Guid sessionId,
        SaveSessionPlanRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await LoadSessionForStaffAsync(db, ac, sessionId, ct);

        var inputs = req.Items ?? [];
        if (inputs.Length > 60)
        {
            throw new ApiException(400, "El plan admite como máximo 60 ejercicios.");
        }

        var drillIds = inputs.Where(i => i.DrillId is not null).Select(i => i.DrillId!.Value).Distinct().ToList();
        if (drillIds.Count > 0)
        {
            var existing = await db.Drills.AsNoTracking().Where(d => drillIds.Contains(d.Id) && d.AcademyId == ac.AcademyId).Select(d => d.Id).ToListAsync(ct);
            if (existing.Count != drillIds.Count)
            {
                throw new ApiException(400, "Algún ejercicio de la biblioteca no existe en la academia.");
            }
        }

        var now = clock.UtcNow;
        var items = new List<SessionPlanItem>();
        try
        {
            for (var i = 0; i < inputs.Length; i++)
            {
                var input = inputs[i];
                items.Add(SessionPlanItem.Create(ac.AcademyId, sessionId, input.DrillId, input.Name, input.Description, input.DurationSeconds, input.RestSeconds, input.Sets, i, now));
            }
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del plan inválidos.", ex.Message);
        }

        await using var tx = await db.Database.BeginTransactionAsync(ct);
        await db.SessionPlanItems.Where(i => i.SessionId == sessionId).ExecuteDeleteAsync(ct);
        db.SessionPlanItems.AddRange(items);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "session.plan_saved", "session", sessionId.ToString(),
            after: new { Items = items.Count, TotalSeconds = items.Sum(i => i.DurationSeconds) },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        return Results.Ok(await BuildSessionPlanAsync(db, sessionId, ct));
    }

    /// <summary>Guarda el resultado de ejecutar los ejercicios con el temporizador (hecho / saltado / tiempo real).</summary>
    private static async Task<IResult> SavePlanRun(
        Guid sessionId,
        SavePlanRunRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await LoadSessionForStaffAsync(db, ac, sessionId, ct);
        var inputs = req.Items ?? [];
        var now = clock.UtcNow;
        var items = await db.SessionPlanItems.Where(i => i.SessionId == sessionId).ToListAsync(ct);
        foreach (var input in inputs)
        {
            var item = items.FirstOrDefault(i => i.Id == input.ItemId);
            if (item is null)
            {
                continue;
            }

            if (!Enum.TryParse<PlanItemStatus>(input.Status, ignoreCase: true, out var status) || !Enum.IsDefined(status))
            {
                throw new ApiException(400, "Estado de ejecución inválido. Use Pending, Done o Skipped.");
            }

            item.MarkRun(status, input.StartedAt, input.CompletedAt, input.ElapsedSeconds, now);
        }

        await db.SaveChangesAsync(ct);
        return Results.Ok(await BuildSessionPlanAsync(db, sessionId, ct));
    }
}
