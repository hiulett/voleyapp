using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record AcceptInvitationRequest(string Token, string? FullName, string Password, string? DeviceId, string? Relationship);

public sealed record CreateInvitationRequest(string Email, string Role, Guid? PlayerId, Guid? TeamId, string? Relationship);

public sealed record InvitationTokenDto(Guid Id, string Email, string Role, string Token, DateTimeOffset ExpiresAt);

public sealed record InvitationDto(
    Guid Id,
    string Email,
    string Role,
    string Status,
    Guid? PlayerId,
    Guid? TeamId,
    DateTimeOffset ExpiresAt,
    DateTimeOffset CreatedAt,
    DateTimeOffset? AcceptedAt);

public static class InvitationEndpoints
{
    public static void MapInvitationEndpoints(this IEndpointRouteBuilder app)
    {
        var anonymous = app.MapGroup("/api/v1/invitations").WithTags("Invitations").AllowAnonymous();
        anonymous.MapPost("/accept", Accept).RequireRateLimiting("auth");

        var group = app.MapGroup("/api/v1/invitations").WithTags("Invitations").RequireAuthorization();
        group.MapGet("", List);
        group.MapPost("", Create);
        group.MapPost("/{id:guid}/revoke", Revoke);
    }

    private static async Task<IResult> Accept(
        AcceptInvitationRequest req,
        VoleyDbContext db,
        ITenantContext tenant,
        IPasswordHasher hasher,
        IAuthTokenService tokens,
        AuthOptions options,
        IDateTimeProvider clock,
        IAuditService audit,
        HttpContext http,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(req.Token))
        {
            throw new ApiException(400, "El token de invitación es obligatorio.");
        }

        if (string.IsNullOrEmpty(req.Password) || req.Password.Length < 10)
        {
            throw new ApiException(400, "La contraseña debe tener al menos 10 caracteres.");
        }

        var now = clock.UtcNow;
        var tokenHash = tokens.HashToken(req.Token);

        await using var tx = await db.Database.BeginTransactionAsync(ct);

        // La política RLS de invitations permite leer únicamente la invitación cuyo hash de token se presenta.
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT set_config('app.invitation_token_hash', {tokenHash}, false)", ct);

        var invitation = await db.Invitations.FirstOrDefaultAsync(i => i.TokenHash == tokenHash, ct)
            ?? throw new ApiException(404, "Invitación no encontrada.");

        tenant.SetAcademy(invitation.AcademyId);
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT set_config('app.academy_id', {invitation.AcademyId.ToString()}, false)", ct);

        if (invitation.Status != InvitationStatus.Pending)
        {
            throw new ApiException(409, "La invitación ya fue utilizada o revocada.");
        }

        if (invitation.IsExpired(now))
        {
            invitation.Expire();
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
            throw new ApiException(410, "La invitación expiró. Solicita una nueva.");
        }

        var academy = await db.Academies.FirstOrDefaultAsync(a => a.Id == invitation.AcademyId, ct)
            ?? throw new ApiException(404, "Academia no encontrada.");
        if (academy.Status != AcademyStatus.Active)
        {
            throw new ApiException(403, "La academia está suspendida.");
        }

        // Usuario: si no existe se crea; si existe debe demostrar que es suyo con la contraseña actual.
        var user = await db.Users.FirstOrDefaultAsync(u => u.Email == invitation.Email, ct);
        if (user is null)
        {
            if (string.IsNullOrWhiteSpace(req.FullName))
            {
                throw new ApiException(400, "El nombre completo es obligatorio para crear la cuenta.");
            }

            user = User.Create(invitation.Email, req.FullName, hasher.Hash(req.Password), now);
            db.Users.Add(user);
        }
        else if (!user.IsActive || !hasher.Verify(req.Password, user.PasswordHash))
        {
            throw new ApiException(401, "Ya existe una cuenta con este correo. Ingresa tu contraseña actual para aceptar la invitación.");
        }

        // Reglas por rol
        Player? invitedPlayer = null;
        if (invitation.Role is Role.Guardian or Role.Player)
        {
            invitedPlayer = invitation.PlayerId is null
                ? null
                : await db.Players.FirstOrDefaultAsync(p => p.Id == invitation.PlayerId, ct);
            if (invitedPlayer is null)
            {
                throw new ApiException(409, "La jugadora vinculada a la invitación ya no existe.");
            }
        }

        if (invitation.Role == Role.Player)
        {
            if (invitedPlayer!.Status != PlayerStatus.Active)
            {
                throw new ApiException(409, "La cuenta de la jugadora solo puede activarse después del consentimiento del acudiente.");
            }

            if (invitedPlayer.UserId is not null && invitedPlayer.UserId != user.Id)
            {
                throw new ApiException(409, "La jugadora ya está vinculada a otra cuenta.");
            }
        }

        if (invitation.Role is Role.Coach or Role.Assistant && invitation.TeamId is not null)
        {
            if (!await db.Teams.AnyAsync(t => t.Id == invitation.TeamId, ct))
            {
                throw new ApiException(409, "El equipo de la invitación ya no existe.");
            }
        }

        // Membresía y rol
        var membership = await db.Memberships
            .Include(m => m.Roles)
            .FirstOrDefaultAsync(m => m.AcademyId == invitation.AcademyId && m.UserId == user.Id, ct);

        if (membership is null)
        {
            membership = AcademyMembership.Create(invitation.AcademyId, user.Id, now, invitation.Role);
            db.Memberships.Add(membership);
        }
        else
        {
            if (membership.Status == MembershipStatus.Revoked)
            {
                throw new ApiException(403, "Tu acceso a esta academia fue revocado.");
            }

            membership.AddRole(invitation.Role, now);
        }

        // Vínculos según el rol
        if (invitation.Role == Role.Guardian)
        {
            var alreadyLinked = await db.PlayerGuardians.AnyAsync(
                g => g.PlayerId == invitedPlayer!.Id && g.GuardianMembershipId == membership.Id && g.UnlinkedAt == null, ct);
            if (!alreadyLinked)
            {
                var hasGuardian = await db.PlayerGuardians.AnyAsync(
                    g => g.PlayerId == invitedPlayer!.Id && g.UnlinkedAt == null, ct);
                db.PlayerGuardians.Add(PlayerGuardian.Link(
                    invitation.AcademyId,
                    invitedPlayer!.Id,
                    membership.Id,
                    invitation.Relationship ?? "Acudiente",
                    !hasGuardian,
                    now));
            }
        }
        else if (invitation.Role == Role.Player)
        {
            if (invitedPlayer!.UserId is null)
            {
                invitedPlayer.LinkUser(user.Id, now);
            }
        }
        else if (invitation.Role is Role.Coach or Role.Assistant && invitation.TeamId is not null)
        {
            var staffRole = invitation.Role == Role.Coach ? StaffRole.Coach : StaffRole.Assistant;
            var alreadyAssigned = await db.TeamStaff.AnyAsync(
                s => s.TeamId == invitation.TeamId && s.MembershipId == membership.Id && s.StaffRole == staffRole && s.RemovedAt == null, ct);
            if (!alreadyAssigned)
            {
                db.TeamStaff.Add(TeamStaff.Assign(invitation.AcademyId, invitation.TeamId.Value, membership.Id, staffRole, now));
            }
        }

        invitation.Accept(now);
        await db.SaveChangesAsync(ct);

        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT set_config('app.invitation_token_hash', {string.Empty}, false)", ct);

        var (accessToken, expiresAt, refreshToken) = await AuthEndpoints.IssueTokensAsync(
            db, tokens, options, clock, user, req.DeviceId, ct);

        await audit.LogAsync(
            invitation.AcademyId, user.Id, membership.Id, "invitation.accepted", "invitation", invitation.Id.ToString(),
            after: new { invitation.Email, Role = invitation.Role.ToString(), invitation.PlayerId, invitation.TeamId },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        var memberships = new[]
        {
            new MembershipDto(
                academy.Id,
                academy.Name,
                academy.Status.ToString(),
                membership.Roles.Select(r => r.Role.ToString()).ToArray())
        };

        return Results.Ok(new AuthResponse(
            accessToken, expiresAt, refreshToken,
            user.Id, user.FullName, user.Email, user.IsPlatformAdmin, memberships));
    }

    private static async Task<IResult> Create(
        CreateInvitationRequest req,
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
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        if (string.IsNullOrWhiteSpace(req.Email) || !req.Email.Contains('@'))
        {
            throw new ApiException(400, "Correo electrónico inválido.");
        }

        if (!Enum.TryParse<Role>(req.Role, ignoreCase: true, out var role))
        {
            throw new ApiException(400, "Rol inválido. Use AcademyAdmin, Coach, Assistant, Guardian o Player.");
        }

        if (role == Role.Guardian)
        {
            if (req.PlayerId is null || !await db.Players.AnyAsync(p => p.Id == req.PlayerId, ct))
            {
                throw new ApiException(400, "La invitación de acudiente requiere una jugadora válida de la academia.");
            }
        }

        if (role == Role.Player)
        {
            var player = req.PlayerId is null ? null : await db.Players.FirstOrDefaultAsync(p => p.Id == req.PlayerId, ct);
            if (player is null)
            {
                throw new ApiException(400, "La invitación de jugadora requiere una jugadora válida de la academia.");
            }

            if (player.Status != PlayerStatus.Active)
            {
                throw new ApiException(409, "La jugadora debe estar activa (con consentimiento registrado) antes de invitar su cuenta.");
            }
        }

        if (req.TeamId is not null && !await db.Teams.AnyAsync(t => t.Id == req.TeamId, ct))
        {
            throw new ApiException(400, "Equipo no encontrado en la academia.");
        }

        var now = clock.UtcNow;
        var token = tokens.GenerateOpaqueToken();
        var invitation = Invitation.Create(
            ac.AcademyId,
            req.Email,
            role,
            tokens.HashToken(token),
            now.AddDays(options.InvitationExpiryDays),
            now,
            ac.UserId,
            req.PlayerId,
            req.TeamId,
            req.Relationship);

        db.Invitations.Add(invitation);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "invitation.created", "invitation", invitation.Id.ToString(),
            after: new { invitation.Email, Role = role.ToString(), invitation.PlayerId, invitation.TeamId },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created(
            $"/api/v1/invitations/{invitation.Id}",
            new InvitationTokenDto(invitation.Id, invitation.Email, role.ToString(), token, invitation.ExpiresAt));
    }

    private static async Task<IResult> List(
        ClaimsPrincipal principal,
        HttpContext http,
        VoleyDbContext db,
        AcademyContext ac,
        CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        var items = await db.Invitations.AsNoTracking()
            .OrderByDescending(i => i.CreatedAt)
            .Select(i => new InvitationDto(
                i.Id, i.Email, i.Role.ToString(), i.Status.ToString(), i.PlayerId, i.TeamId, i.ExpiresAt, i.CreatedAt, i.AcceptedAt))
            .ToListAsync(ct);

        return Results.Ok(items);
    }

    private static async Task<IResult> Revoke(
        Guid id,
        ClaimsPrincipal principal,
        HttpContext http,
        VoleyDbContext db,
        AcademyContext ac,
        IAuditService audit,
        IDateTimeProvider clock,
        CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        var invitation = await db.Invitations.FirstOrDefaultAsync(i => i.Id == id, ct)
            ?? throw new ApiException(404, "Invitación no encontrada.");
        if (invitation.Status != InvitationStatus.Pending)
        {
            throw new ApiException(409, "Solo se pueden revocar invitaciones pendientes.");
        }

        invitation.Revoke();
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "invitation.revoked", "invitation", invitation.Id.ToString(),
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }
}
