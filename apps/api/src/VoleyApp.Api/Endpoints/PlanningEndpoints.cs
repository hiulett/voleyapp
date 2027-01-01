using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record DrillDto(Guid Id, string Name, string? Description, string Category, string? Focus, int DurationMinutes, int? PlayersNeeded, bool IsActive);
public sealed record DrillRequest(string Name, string? Description, string? Category, string? Focus, int DurationMinutes, int? PlayersNeeded);
public sealed record PlanItemInput(Guid? DrillId, string Name, string? Description, int DurationMinutes);
public sealed record SaveSessionPlanRequest(PlanItemInput[] Items);
public sealed record PlanItemDto(Guid Id, Guid? DrillId, string Name, string? Description, int DurationMinutes, int SortOrder);
public sealed record SessionPlanDto(Guid SessionId, int TotalMinutes, PlanItemDto[] Items);

/// <summary>Planificador de entrenamientos: biblioteca de ejercicios (drills) y plan de cada sesión.</summary>
public static class PlanningEndpoints
{
    public static void MapPlanningEndpoints(this IEndpointRouteBuilder app)
    {
        var drills = app.MapGroup("/api/v1/drills").WithTags("Planning").RequireAuthorization();
        drills.MapGet("", ListDrills);
        drills.MapPost("", CreateDrill);
        drills.MapPatch("/{id:guid}", UpdateDrill);
        drills.MapDelete("/{id:guid}", DeactivateDrill);

        var plans = app.MapGroup("/api/v1/sessions/{sessionId:guid}/plan").WithTags("Planning").RequireAuthorization();
        plans.MapGet("", GetPlan);
        plans.MapPut("", SavePlan);
    }

    private static DrillDto ToDto(Drill d) => new(d.Id, d.Name, d.Description, d.Category, d.Focus, d.DurationMinutes, d.PlayersNeeded, d.IsActive);

    private static void RequirePlanner(AcademyContext ac)
    {
        if (!ac.IsAdmin && !ac.IsCoach)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador pueden gestionar la biblioteca de ejercicios.");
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
            drill = Drill.Create(ac.AcademyId, req.Name, req.Description, req.Category, req.Focus, req.DurationMinutes, req.PlayersNeeded, ac.UserId, clock.UtcNow);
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
            drill.Update(req.Name, req.Description, req.Category, req.Focus, req.DurationMinutes, req.PlayersNeeded, clock.UtcNow);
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

    private static async Task<IResult> GetPlan(
        Guid sessionId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await LoadSessionForStaffAsync(db, ac, sessionId, ct);
        return Results.Ok(await BuildPlanAsync(db, sessionId, ct));
    }

    private static async Task<IResult> SavePlan(
        Guid sessionId,
        SaveSessionPlanRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await LoadSessionForStaffAsync(db, ac, sessionId, ct);

        var inputs = req.Items ?? [];
        if (inputs.Length > 40)
        {
            throw new ApiException(400, "El plan admite como máximo 40 ejercicios.");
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
                items.Add(SessionPlanItem.Create(ac.AcademyId, sessionId, input.DrillId, input.Name, input.Description, input.DurationMinutes, i, now));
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
            after: new { Items = items.Count, TotalMinutes = items.Sum(i => i.DurationMinutes) },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        return Results.Ok(await BuildPlanAsync(db, sessionId, ct));
    }

    private static async Task<SessionPlanDto> BuildPlanAsync(VoleyDbContext db, Guid sessionId, CancellationToken ct)
    {
        var items = await db.SessionPlanItems.AsNoTracking()
            .Where(i => i.SessionId == sessionId)
            .OrderBy(i => i.SortOrder)
            .ToListAsync(ct);
        return new SessionPlanDto(
            sessionId,
            items.Sum(i => i.DurationMinutes),
            items.Select(i => new PlanItemDto(i.Id, i.DrillId, i.Name, i.Description, i.DurationMinutes, i.SortOrder)).ToArray());
    }
}
