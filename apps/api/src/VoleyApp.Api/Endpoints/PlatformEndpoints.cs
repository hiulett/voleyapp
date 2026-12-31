using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateAcademyRequest(string Name, string Slug, string AdminEmail);

public sealed record PlatformInvitationRequest(string Email, string Role);

public sealed record AcademyDto(Guid Id, string Name, string Slug, string Status, DateTimeOffset CreatedAt);

public sealed record AcademyCreatedResponse(Guid Id, string Name, string Slug, string Status, InvitationTokenDto AdminInvitation);

public static class PlatformEndpoints
{
    public static void MapPlatformEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/platform").WithTags("Platform").RequireAuthorization();
        group.MapGet("/academies", List);
        group.MapPost("/academies", Create);
        group.MapPost("/academies/{id:guid}/suspend", Suspend);
        group.MapPost("/academies/{id:guid}/reactivate", Reactivate);
        group.MapPost("/academies/{id:guid}/invitations", CreateInvitation);
    }

    private static async Task<IResult> List(
        ClaimsPrincipal principal,
        VoleyDbContext db,
        AcademyContext ac,
        CancellationToken ct)
    {
        await ac.RequirePlatformAdminAsync(principal.UserId(), ct);

        var items = await db.Academies.AsNoTracking()
            .OrderByDescending(a => a.CreatedAt)
            .Select(a => new AcademyDto(a.Id, a.Name, a.Slug, a.Status.ToString(), a.CreatedAt))
            .ToListAsync(ct);

        return Results.Ok(items);
    }

    private static async Task<IResult> Create(
        CreateAcademyRequest req,
        ClaimsPrincipal principal,
        HttpContext http,
        VoleyDbContext db,
        AcademyContext ac,
        IAuthTokenService tokens,
        AuthOptions options,
        IDateTimeProvider clock,
        IAuditService audit,
        CancellationToken ct)
    {
        var userId = principal.UserId();
        await ac.RequirePlatformAdminAsync(userId, ct);

        if (string.IsNullOrWhiteSpace(req.Name) || string.IsNullOrWhiteSpace(req.Slug) || string.IsNullOrWhiteSpace(req.AdminEmail))
        {
            throw new ApiException(400, "Nombre, slug y correo del administrador son obligatorios.");
        }

        var slug = Academy.NormalizeSlug(req.Slug);
        if (await db.Academies.AnyAsync(a => a.Slug == slug, ct))
        {
            throw new ApiException(409, "Ya existe una academia con ese slug.");
        }

        var now = clock.UtcNow;
        var academy = Academy.Create(req.Name, slug, now);
        db.Academies.Add(academy);
        await db.SaveChangesAsync(ct);

        // La academia recién creada es el tenant de esta operación (invitación + auditoría).
        await ac.EnterTenantAsync(academy.Id, ct);

        var token = tokens.GenerateOpaqueToken();
        var invitation = Invitation.Create(
            academy.Id,
            req.AdminEmail,
            Role.AcademyAdmin,
            tokens.HashToken(token),
            now.AddDays(options.InvitationExpiryDays),
            now,
            userId);

        db.Invitations.Add(invitation);
        await audit.LogAsync(
            academy.Id, userId, null, "academy.created", "academy", academy.Id.ToString(),
            after: new { academy.Name, academy.Slug, Status = academy.Status.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await audit.LogAsync(
            academy.Id, userId, null, "invitation.created", "invitation", invitation.Id.ToString(),
            after: new { invitation.Email, Role = invitation.Role.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created(
            $"/api/v1/platform/academies/{academy.Id}",
            new AcademyCreatedResponse(
                academy.Id, academy.Name, academy.Slug, academy.Status.ToString(),
                new InvitationTokenDto(invitation.Id, invitation.Email, invitation.Role.ToString(), token, invitation.ExpiresAt)));
    }

    private static async Task<IResult> Suspend(
        Guid id,
        ClaimsPrincipal principal,
        HttpContext http,
        VoleyDbContext db,
        AcademyContext ac,
        IDateTimeProvider clock,
        IAuditService audit,
        CancellationToken ct)
    {
        var userId = principal.UserId();
        await ac.RequirePlatformAdminAsync(userId, ct);

        var academy = await db.Academies.FirstOrDefaultAsync(a => a.Id == id, ct)
            ?? throw new ApiException(404, "Academia no encontrada.");

        var now = clock.UtcNow;
        var before = academy.Status.ToString();
        academy.Suspend(now);
        await ac.EnterTenantAsync(academy.Id, ct);
        await audit.LogAsync(
            academy.Id, userId, null, "academy.suspended", "academy", academy.Id.ToString(),
            before: new { Status = before }, after: new { Status = academy.Status.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(new AcademyDto(academy.Id, academy.Name, academy.Slug, academy.Status.ToString(), academy.CreatedAt));
    }

    private static async Task<IResult> Reactivate(
        Guid id,
        ClaimsPrincipal principal,
        HttpContext http,
        VoleyDbContext db,
        AcademyContext ac,
        IDateTimeProvider clock,
        IAuditService audit,
        CancellationToken ct)
    {
        var userId = principal.UserId();
        await ac.RequirePlatformAdminAsync(userId, ct);

        var academy = await db.Academies.FirstOrDefaultAsync(a => a.Id == id, ct)
            ?? throw new ApiException(404, "Academia no encontrada.");

        var now = clock.UtcNow;
        var before = academy.Status.ToString();
        academy.Reactivate(now);
        await ac.EnterTenantAsync(academy.Id, ct);
        await audit.LogAsync(
            academy.Id, userId, null, "academy.reactivated", "academy", academy.Id.ToString(),
            before: new { Status = before }, after: new { Status = academy.Status.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(new AcademyDto(academy.Id, academy.Name, academy.Slug, academy.Status.ToString(), academy.CreatedAt));
    }

    private static async Task<IResult> CreateInvitation(
        Guid id,
        PlatformInvitationRequest req,
        ClaimsPrincipal principal,
        HttpContext http,
        VoleyDbContext db,
        AcademyContext ac,
        IAuthTokenService tokens,
        AuthOptions options,
        IDateTimeProvider clock,
        IAuditService audit,
        CancellationToken ct)
    {
        var userId = principal.UserId();
        await ac.RequirePlatformAdminAsync(userId, ct);

        var academy = await db.Academies.FirstOrDefaultAsync(a => a.Id == id, ct)
            ?? throw new ApiException(404, "Academia no encontrada.");
        if (!Enum.TryParse<Role>(req.Role, ignoreCase: true, out var role) || role != Role.AcademyAdmin)
        {
            throw new ApiException(400, "Desde plataforma solo se pueden invitar administradores de academia (AcademyAdmin).");
        }

        if (string.IsNullOrWhiteSpace(req.Email) || !req.Email.Contains('@'))
        {
            throw new ApiException(400, "Correo electrónico inválido.");
        }

        await ac.EnterTenantAsync(academy.Id, ct);

        var now = clock.UtcNow;
        var token = tokens.GenerateOpaqueToken();
        var invitation = Invitation.Create(
            academy.Id,
            req.Email,
            Role.AcademyAdmin,
            tokens.HashToken(token),
            now.AddDays(options.InvitationExpiryDays),
            now,
            userId);

        db.Invitations.Add(invitation);
        await audit.LogAsync(
            academy.Id, userId, null, "invitation.created", "invitation", invitation.Id.ToString(),
            after: new { invitation.Email, Role = role.ToString(), Origin = "platform" },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created(
            $"/api/v1/invitations/{invitation.Id}",
            new InvitationTokenDto(invitation.Id, invitation.Email, role.ToString(), token, invitation.ExpiresAt));
    }
}
