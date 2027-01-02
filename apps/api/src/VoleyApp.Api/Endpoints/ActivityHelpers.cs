using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

/// <summary>Utilidades compartidas entre prácticas (sesiones) y partidos para convocatoria y copia de planes.</summary>
internal static class ActivityHelpers
{
    public static (DateTimeOffset Start, DateTimeOffset End) ResolveWindow(DateTimeOffset? scheduledStart, DateTimeOffset? scheduledEnd, bool startNow, DateTimeOffset now)
    {
        var start = startNow ? now : (scheduledStart ?? now);
        var end = scheduledEnd ?? start.AddMinutes(90);
        if (end <= start)
        {
            throw new ApiException(400, "La hora de fin debe ser posterior a la hora de inicio.");
        }

        return (start, end);
    }

    public static async Task<List<Guid>> RosterForTeamAsync(VoleyDbContext db, Guid teamId, DateOnly date, CancellationToken ct)
    {
        return await (
            from tp in db.TeamPlayers
            join p in db.Players on tp.PlayerId equals p.Id
            where tp.TeamId == teamId && tp.LeftOn == null && tp.JoinedOn <= date && p.Status == PlayerStatus.Active
            select tp.PlayerId).ToListAsync(ct);
    }

    public static async Task<int> AddRosterAsync(
        VoleyDbContext db, Guid academyId, Guid teamId, Guid? sessionId, Guid? matchId, DateOnly date, DateTimeOffset now, CancellationToken ct)
    {
        var roster = await RosterForTeamAsync(db, teamId, date, ct);
        foreach (var playerId in roster)
        {
            var rowId = Guid.CreateVersion7(now);
            db.SessionPlayers.Add(sessionId is not null
                ? SessionPlayer.CreateForSession(academyId, sessionId.Value, playerId, id: rowId)
                : SessionPlayer.CreateForMatch(academyId, matchId!.Value, playerId, id: rowId));
        }

        return roster.Count;
    }

    public static async Task<TrainingPlan> LoadActivePlanAsync(VoleyDbContext db, Guid academyId, Guid planId, Guid teamId, CancellationToken ct)
    {
        var plan = await db.TrainingPlans.AsNoTracking().FirstOrDefaultAsync(p => p.Id == planId && p.IsActive && p.AcademyId == academyId, ct)
            ?? throw new ApiException(400, "El plan indicado no existe o está inactivo.");
        if (plan.TeamId is not null && plan.TeamId != teamId)
        {
            throw new ApiException(400, "El plan indicado pertenece a otro equipo.");
        }

        return plan;
    }

    public static async Task<List<SessionPlanItem>> CopyPlanToSessionAsync(
        VoleyDbContext db, Guid academyId, Guid sessionId, Guid planId, DateTimeOffset now, CancellationToken ct)
    {
        var planItems = await db.TrainingPlanItems.AsNoTracking()
            .Where(i => i.PlanId == planId)
            .OrderBy(i => i.SortOrder)
            .ToListAsync(ct);
        var copies = new List<SessionPlanItem>(planItems.Count);
        for (var i = 0; i < planItems.Count; i++)
        {
            var source = planItems[i];
            copies.Add(SessionPlanItem.Create(
                academyId, sessionId, source.Kind, source.DrillId, source.ChallengeDefinitionId, source.Name,
                source.Description, source.DurationSeconds, source.RestSeconds, source.Sets, i, now));
        }

        return copies;
    }
}
