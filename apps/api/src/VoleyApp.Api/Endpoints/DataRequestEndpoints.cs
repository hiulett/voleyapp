using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateDataRequest(string Type, string Description);

public sealed record ResolveDataRequest(string Status, string ResolutionNotes);

public sealed record DataRequestDto(
    Guid Id,
    Guid PlayerId,
    Guid RequestedByUserId,
    string Type,
    string Status,
    string Description,
    string? ResolutionNotes,
    DateTimeOffset CreatedAt,
    DateTimeOffset? ResolvedAt);

public static class DataRequestEndpoints
{
    public static void MapDataRequestEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapPost("/api/v1/players/{playerId:guid}/data-requests", Create)
            .WithTags("DataRequests").RequireAuthorization();
        app.MapGet("/api/v1/data-requests", List)
            .WithTags("DataRequests").RequireAuthorization();
        app.MapPost("/api/v1/data-requests/{id:guid}/resolve", Resolve)
            .WithTags("DataRequests").RequireAuthorization();
    }

    private static async Task<IResult> Create(
        Guid playerId,
        CreateDataRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        if (!await db.Players.AnyAsync(p => p.Id == playerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        if (!await ac.IsGuardianOfAsync(playerId, ct))
        {
            throw new ApiException(403, "Solo el acudiente vinculado puede crear solicitudes sobre los datos de su hija.");
        }

        if (!Enum.TryParse<DataSubjectRequestType>(req.Type, ignoreCase: true, out var type))
        {
            throw new ApiException(400, "Tipo de solicitud inválido. Use Access, Rectification o Deletion.");
        }

        var request = DataSubjectRequest.Create(ac.AcademyId, playerId, ac.UserId, type, req.Description, clock.UtcNow);
        db.DataSubjectRequests.Add(request);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "data_request.created", "data_request", request.Id.ToString(),
            after: new { request.PlayerId, Type = type.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created($"/api/v1/data-requests/{request.Id}", ToDto(request));
    }

    private static async Task<IResult> List(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        var items = await db.DataSubjectRequests.AsNoTracking()
            .OrderByDescending(r => r.CreatedAt)
            .Select(r => new DataRequestDto(
                r.Id, r.PlayerId, r.RequestedByUserId, r.Type.ToString(), r.Status.ToString(),
                r.Description, r.ResolutionNotes, r.CreatedAt, r.ResolvedAt))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> Resolve(
        Guid id,
        ResolveDataRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        var request = await db.DataSubjectRequests.FirstOrDefaultAsync(r => r.Id == id, ct)
            ?? throw new ApiException(404, "Solicitud no encontrada.");

        if (!Enum.TryParse<DataSubjectRequestStatus>(req.Status, ignoreCase: true, out var status))
        {
            throw new ApiException(400, "Estado inválido. Use Resolved o Rejected.");
        }

        var before = request.Status.ToString();
        request.Resolve(status, req.ResolutionNotes, clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "data_request.resolved", "data_request", request.Id.ToString(),
            before: new { Status = before }, after: new { Status = request.Status.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(ToDto(request));
    }

    private static DataRequestDto ToDto(DataSubjectRequest r) => new(
        r.Id, r.PlayerId, r.RequestedByUserId, r.Type.ToString(), r.Status.ToString(),
        r.Description, r.ResolutionNotes, r.CreatedAt, r.ResolvedAt);
}
