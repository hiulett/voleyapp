using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record AuditEntryDto(
    long Id,
    string Action,
    string EntityType,
    string? EntityId,
    Guid? ActorUserId,
    Guid? ActorMembershipId,
    DateTimeOffset OccurredAt,
    string? BeforeJson,
    string? AfterJson);

public static class AuditEndpoints
{
    public static void MapAuditEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/v1/audit", List).WithTags("Audit").RequireAuthorization();
    }

    private static async Task<IResult> List(
        int? limit,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        var take = Math.Clamp(limit ?? 50, 1, 200);
        var items = await db.AuditLogs.AsNoTracking()
            .OrderByDescending(a => a.OccurredAt).ThenByDescending(a => a.Id)
            .Take(take)
            .Select(a => new AuditEntryDto(
                a.Id, a.Action, a.EntityType, a.EntityId, a.ActorUserId, a.ActorMembershipId,
                a.OccurredAt, a.BeforeJson, a.AfterJson))
            .ToListAsync(ct);
        return Results.Ok(items);
    }
}
