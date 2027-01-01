using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record PlayerDto(
    Guid Id,
    string FullName,
    DateOnly BirthDate,
    string? Position,
    int? JerseyNumber,
    string? UniformSize,
    string? EmergencyContactName,
    string? EmergencyContactPhone,
    string Status,
    DateOnly JoinedOn,
    Guid? TeamId,
    string? TeamName,
    MedicalDto? Medical,
    string[] ActiveConsents);

public sealed record MedicalDto(string? Allergies, string? Injuries, DateTimeOffset UpdatedAt);

public sealed record CreatePlayerRequest(
    string FullName,
    DateOnly BirthDate,
    string? Position,
    int? JerseyNumber,
    string? UniformSize,
    string? EmergencyContactName,
    string? EmergencyContactPhone,
    Guid? TeamId,
    bool? GuardianConsentSigned = null,
    string? ConsentEvidence = null);

public sealed record UpdatePlayerRequest(
    string FullName,
    DateOnly BirthDate,
    string? Position,
    int? JerseyNumber,
    string? UniformSize,
    string? EmergencyContactName,
    string? EmergencyContactPhone);

public sealed record PlayerListItemDto(Guid Id, string FullName, DateOnly BirthDate, string Status, int? JerseyNumber, Guid? TeamId);

public sealed record UpdateMedicalRequest(string? Allergies, string? Injuries);

public sealed record AssignTeamRequest(Guid TeamId, DateOnly? JoinedOn);

public sealed record LinkGuardianRequest(Guid GuardianMembershipId, string? Relationship, bool IsPrimary);

public sealed record GrantConsentRequest(string Type, string PolicyVersion, string TextHash, string? EvidenceJson);

public sealed record ConsentDto(Guid Id, string Type, string PolicyVersion, string TextHash, DateTimeOffset GrantedAt, DateTimeOffset? RevokedAt);

public sealed record ConsentResultDto(ConsentDto Consent, string PlayerStatus);

public static class PlayerEndpoints
{
    public static void MapPlayerEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/players").WithTags("Players").RequireAuthorization();
        group.MapGet("", List);
        group.MapPost("", Create);
        group.MapGet("/{id:guid}", GetById);
        group.MapPatch("/{id:guid}", Update);
        group.MapPut("/{id:guid}/medical", UpsertMedical);
        group.MapPost("/{id:guid}/team", AssignTeam);
        group.MapPost("/{id:guid}/guardians", LinkGuardian);
        group.MapGet("/{id:guid}/consents", ListConsents);
        group.MapPost("/{id:guid}/consents", GrantConsent);
        group.MapPost("/{id:guid}/consents/{consentId:guid}/revoke", RevokeConsent);
    }

    private static async Task<IResult> List(
        Guid? teamId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        IQueryable<Player> query = db.Players.AsNoTracking();
        if (!ac.IsAdmin)
        {
            var allowed = new HashSet<Guid>();

            if (ac.IsStaff)
            {
                var teamIds = await db.TeamStaff
                    .Where(s => s.MembershipId == ac.MembershipId && s.RemovedAt == null)
                    .Select(s => s.TeamId).ToListAsync(ct);
                foreach (var id in await db.TeamPlayers.Where(tp => teamIds.Contains(tp.TeamId) && tp.LeftOn == null).Select(tp => tp.PlayerId).ToListAsync(ct))
                {
                    allowed.Add(id);
                }
            }

            if (ac.IsGuardian)
            {
                foreach (var id in await db.PlayerGuardians
                    .Where(g => g.GuardianMembershipId == ac.MembershipId && g.UnlinkedAt == null)
                    .Select(g => g.PlayerId).ToListAsync(ct))
                {
                    allowed.Add(id);
                }
            }

            if (ac.IsPlayer)
            {
                foreach (var id in await db.Players.Where(p => p.UserId == ac.UserId).Select(p => p.Id).ToListAsync(ct))
                {
                    allowed.Add(id);
                }
            }

            query = query.Where(p => allowed.Contains(p.Id));
        }

        if (teamId is not null)
        {
            query = query.Where(p => db.TeamPlayers.Any(tp => tp.PlayerId == p.Id && tp.TeamId == teamId && tp.LeftOn == null));
        }

        var players = await query.OrderBy(p => p.FullName).ToListAsync(ct);
        var playerIds = players.Select(p => p.Id).ToList();
        var activeTeams = await db.TeamPlayers.AsNoTracking()
            .Where(tp => playerIds.Contains(tp.PlayerId) && tp.LeftOn == null)
            .ToListAsync(ct);

        var items = players.Select(p => new PlayerListItemDto(
            p.Id, p.FullName, p.BirthDate, p.Status.ToString(), p.JerseyNumber,
            activeTeams.FirstOrDefault(tp => tp.PlayerId == p.Id)?.TeamId)).ToList();

        return Results.Ok(items);
    }

    private static async Task<IResult> Create(
        CreatePlayerRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        // El administrador puede crear en cualquier equipo; el entrenador o asistente solo en su equipo.
        if (!ac.IsAdmin)
        {
            var isStaffOfTeam = ac.IsStaff && req.TeamId is not null && await ac.IsStaffOfTeamAsync(req.TeamId.Value, ct);
            if (!isStaffOfTeam)
            {
                throw new ApiException(403, "Solo el administrador o el personal del equipo pueden agregar jugadoras (el entrenador debe indicar su equipo).");
            }
        }

        if (req.TeamId is not null && !await db.Teams.AnyAsync(t => t.Id == req.TeamId, ct))
        {
            throw new ApiException(400, "Equipo no encontrado en la academia.");
        }

        var now = clock.UtcNow;
        var today = DateOnly.FromDateTime(now.UtcDateTime);
        Player player;
        try
        {
            player = Player.Create(
                ac.AcademyId, req.FullName, req.BirthDate, today, now,
                req.Position, req.JerseyNumber, req.UniformSize, req.EmergencyContactName, req.EmergencyContactPhone);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la jugadora inválidos.", ex.Message);
        }

        await using var tx = await db.Database.BeginTransactionAsync(ct);
        db.Players.Add(player);

        if (req.TeamId is not null)
        {
            db.TeamPlayers.Add(TeamPlayer.Join(ac.AcademyId, req.TeamId.Value, player.Id, today, now));
        }

        if (req.GuardianConsentSigned == true)
        {
            // El acudiente firmó el consentimiento de tratamiento de datos de forma presencial:
            // el personal registra la evidencia y la jugadora queda activa de una vez.
            var hash = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(
                System.Text.Encoding.UTF8.GetBytes($"consentimiento-presencial:{player.Id}:{player.FullName}"))).ToLowerInvariant();
            var evidence = System.Text.Json.JsonSerializer.Serialize(new
            {
                source = "presencial",
                registeredByUserId = ac.UserId,
                note = string.IsNullOrWhiteSpace(req.ConsentEvidence) ? null : req.ConsentEvidence.Trim()
            });
            db.Consents.Add(Consent.Grant(ac.AcademyId, player.Id, ac.UserId, ConsentType.DataProcessing, "presencial-1", hash, evidence, now));
            // 1.ª pasada: inserta jugadora + convocatoria + consentimiento (el trigger exige que exista antes de activar).
            await db.SaveChangesAsync(ct);
            player.Activate(now);
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "player.activated", "player", player.Id.ToString(),
                before: new { Status = nameof(PlayerStatus.PendingConsent) }, after: new { Status = player.Status.ToString(), Source = "consentimiento_presencial" },
                ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "player.created", "player", player.Id.ToString(),
            after: new { player.FullName, Status = player.Status.ToString(), req.TeamId },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        return Results.Created($"/api/v1/players/{player.Id}", new { player.Id, player.FullName, Status = player.Status.ToString() });
    }

    private static async Task<IResult> GetById(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        var player = await db.Players.FirstOrDefaultAsync(p => p.Id == id, ct)
            ?? throw new ApiException(404, "Jugadora no encontrada.");

        var covered = await ac.StaffCoversPlayerAsync(id, ct);
        var isGuardian = await ac.IsGuardianOfAsync(id, ct);
        var isSelf = await ac.IsSelfPlayerAsync(id, ct);
        if (!covered && !isGuardian && !isSelf)
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        MedicalDto? medical = null;
        if (covered || isGuardian)
        {
            var record = await db.PlayerMedical.AsNoTracking().FirstOrDefaultAsync(m => m.PlayerId == id, ct);
            db.SensitiveAccessLogs.Add(SensitiveAccessLog.Create(
                ac.AcademyId, ac.UserId, "player_medical", id.ToString(), $"GET /api/v1/players/{id}", clock.UtcNow));
            await db.SaveChangesAsync(ct);
            medical = record is null ? null : new MedicalDto(record.Allergies, record.Injuries, record.UpdatedAt);
        }

        var activeTeam = await db.TeamPlayers.AsNoTracking().FirstOrDefaultAsync(tp => tp.PlayerId == id && tp.LeftOn == null, ct);
        string? teamName = activeTeam is null
            ? null
            : await db.Teams.Where(t => t.Id == activeTeam.TeamId).Select(t => t.Name).FirstOrDefaultAsync(ct);
        var activeConsents = await db.Consents.AsNoTracking()
            .Where(c => c.PlayerId == id && c.RevokedAt == null)
            .Select(c => c.ConsentType.ToString())
            .ToArrayAsync(ct);

        return Results.Ok(new PlayerDto(
            player.Id, player.FullName, player.BirthDate, player.Position, player.JerseyNumber, player.UniformSize,
            player.EmergencyContactName, player.EmergencyContactPhone, player.Status.ToString(), player.JoinedOn,
            activeTeam?.TeamId, teamName, medical, activeConsents));
    }

    private static async Task<IResult> Update(
        Guid id,
        UpdatePlayerRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        var player = await db.Players.FirstOrDefaultAsync(p => p.Id == id, ct)
            ?? throw new ApiException(404, "Jugadora no encontrada.");
        if (!await ac.StaffCoversPlayerAsync(id, ct))
        {
            throw new ApiException(403, "Solo el administrador o el personal asignado puede editar la ficha.");
        }

        var before = new { player.FullName, player.Position, player.JerseyNumber, player.UniformSize };
        player.UpdateProfile(
            req.FullName, req.BirthDate, req.Position, req.JerseyNumber, req.UniformSize,
            req.EmergencyContactName, req.EmergencyContactPhone, clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "player.updated", "player", player.Id.ToString(),
            before: before, after: new { player.FullName, player.Position, player.JerseyNumber, player.UniformSize },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    private static async Task<IResult> UpsertMedical(
        Guid id,
        UpdateMedicalRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        var player = await db.Players.FirstOrDefaultAsync(p => p.Id == id, ct)
            ?? throw new ApiException(404, "Jugadora no encontrada.");
        if (!await ac.StaffCoversPlayerAsync(id, ct))
        {
            throw new ApiException(403, "Solo el administrador o el personal asignado puede editar los datos médicos.");
        }

        var now = clock.UtcNow;
        var medical = await db.PlayerMedical.FirstOrDefaultAsync(m => m.PlayerId == id, ct);
        if (medical is null)
        {
            medical = PlayerMedical.Create(ac.AcademyId, id, ac.UserId, now);
            db.PlayerMedical.Add(medical);
        }

        medical.Update(req.Allergies, req.Injuries, ac.UserId, now);

        // La auditoría registra que hubo cambio, no el contenido médico.
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "player_medical.updated", "player_medical", player.Id.ToString(),
            after: new { Updated = true }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    private static async Task<IResult> AssignTeam(
        Guid id,
        AssignTeamRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        if (!await db.Players.AnyAsync(p => p.Id == id, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        if (!await db.Teams.AnyAsync(t => t.Id == req.TeamId, ct))
        {
            throw new ApiException(400, "Equipo no encontrado en la academia.");
        }

        var now = clock.UtcNow;
        var joinedOn = req.JoinedOn ?? DateOnly.FromDateTime(now.UtcDateTime);
        var current = await db.TeamPlayers.FirstOrDefaultAsync(tp => tp.PlayerId == id && tp.LeftOn == null, ct);

        if (current is not null)
        {
            if (current.TeamId == req.TeamId)
            {
                throw new ApiException(409, "La jugadora ya pertenece a ese equipo.");
            }

            if (joinedOn < current.JoinedOn)
            {
                throw new ApiException(400, "La fecha de ingreso al nuevo equipo no puede ser anterior a la del equipo actual.");
            }

            current.Leave(joinedOn);
        }

        db.TeamPlayers.Add(TeamPlayer.Join(ac.AcademyId, req.TeamId, id, joinedOn, now));
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "player.team_changed", "player", id.ToString(),
            before: new { TeamId = current?.TeamId }, after: new { TeamId = req.TeamId, JoinedOn = joinedOn },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    private static async Task<IResult> LinkGuardian(
        Guid id,
        LinkGuardianRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        if (!await db.Players.AnyAsync(p => p.Id == id, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var guardianMembership = await db.Memberships.Include(m => m.Roles).FirstOrDefaultAsync(m => m.Id == req.GuardianMembershipId, ct)
            ?? throw new ApiException(404, "Membresía no encontrada en la academia.");
        if (!guardianMembership.Roles.Any(r => r.Role == Role.Guardian))
        {
            throw new ApiException(400, "La membresía indicada no tiene rol de acudiente.");
        }

        if (await db.PlayerGuardians.AnyAsync(g => g.PlayerId == id && g.GuardianMembershipId == req.GuardianMembershipId && g.UnlinkedAt == null, ct))
        {
            throw new ApiException(409, "El acudiente ya está vinculado a la jugadora.");
        }

        var link = PlayerGuardian.Link(ac.AcademyId, id, req.GuardianMembershipId, req.Relationship ?? "Acudiente", req.IsPrimary, clock.UtcNow);
        db.PlayerGuardians.Add(link);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "player_guardian.linked", "player_guardian", link.Id.ToString(),
            after: new { link.PlayerId, link.GuardianMembershipId, link.Relationship, link.IsPrimary },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/players/{id}/guardians/{link.Id}", new { link.Id, link.PlayerId, link.GuardianMembershipId, link.Relationship, link.IsPrimary });
    }

    private static async Task<IResult> ListConsents(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await db.Players.AnyAsync(p => p.Id == id, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var allowed = await ac.StaffCoversPlayerAsync(id, ct) || await ac.IsGuardianOfAsync(id, ct);
        if (!allowed)
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var items = await db.Consents.AsNoTracking()
            .Where(c => c.PlayerId == id)
            .OrderByDescending(c => c.GrantedAt)
            .Select(c => new ConsentDto(c.Id, c.ConsentType.ToString(), c.PolicyVersion, c.TextHash, c.GrantedAt, c.RevokedAt))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> GrantConsent(
        Guid id,
        GrantConsentRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        var player = await db.Players.FirstOrDefaultAsync(p => p.Id == id, ct)
            ?? throw new ApiException(404, "Jugadora no encontrada.");

        if (!await ac.IsGuardianOfAsync(id, ct))
        {
            throw new ApiException(403, "Solo el acudiente vinculado puede registrar consentimientos.");
        }

        if (!Enum.TryParse<ConsentType>(req.Type, ignoreCase: true, out var type))
        {
            throw new ApiException(400, "Tipo de consentimiento inválido. Use DataProcessing, PhotoPublication o BirthdayVisibility.");
        }

        if (string.IsNullOrWhiteSpace(req.PolicyVersion) || string.IsNullOrWhiteSpace(req.TextHash))
        {
            throw new ApiException(400, "La versión de la política y el hash del texto son obligatorios.");
        }

        if (await db.Consents.AnyAsync(c => c.PlayerId == id && c.ConsentType == type && c.RevokedAt == null, ct))
        {
            throw new ApiException(409, "Ya existe un consentimiento activo de ese tipo para la jugadora.");
        }

        var now = clock.UtcNow;
        await using var tx = await db.Database.BeginTransactionAsync(ct);

        var consent = Consent.Grant(ac.AcademyId, id, ac.UserId, type, req.PolicyVersion, req.TextHash, req.EvidenceJson, now);
        db.Consents.Add(consent);
        await db.SaveChangesAsync(ct);

        if (type == ConsentType.DataProcessing && player.Status == PlayerStatus.PendingConsent)
        {
            // El trigger de la base verifica que el consentimiento exista antes de permitir el cambio de estado.
            player.Activate(now);
            await audit.LogAsync(
                ac.AcademyId, ac.UserId, ac.MembershipId, "player.activated", "player", player.Id.ToString(),
                before: new { Status = nameof(PlayerStatus.PendingConsent) }, after: new { Status = player.Status.ToString() },
                ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "consent.granted", "consent", consent.Id.ToString(),
            after: new { PlayerId = id, Type = type.ToString(), consent.PolicyVersion },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);

        return Results.Created(
            $"/api/v1/players/{id}/consents/{consent.Id}",
            new ConsentResultDto(
                new ConsentDto(consent.Id, consent.ConsentType.ToString(), consent.PolicyVersion, consent.TextHash, consent.GrantedAt, consent.RevokedAt),
                player.Status.ToString()));
    }

    private static async Task<IResult> RevokeConsent(
        Guid id,
        Guid consentId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        if (!await db.Players.AnyAsync(p => p.Id == id, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        if (!await ac.IsGuardianOfAsync(id, ct))
        {
            throw new ApiException(403, "Solo el acudiente vinculado puede revocar consentimientos.");
        }

        var consent = await db.Consents.FirstOrDefaultAsync(c => c.Id == consentId && c.PlayerId == id, ct)
            ?? throw new ApiException(404, "Consentimiento no encontrado.");
        if (consent.RevokedAt is not null)
        {
            throw new ApiException(409, "El consentimiento ya fue revocado.");
        }

        consent.Revoke(clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "consent.revoked", "consent", consent.Id.ToString(),
            after: new { PlayerId = id, Type = consent.ConsentType.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(new ConsentDto(consent.Id, consent.ConsentType.ToString(), consent.PolicyVersion, consent.TextHash, consent.GrantedAt, consent.RevokedAt));
    }
}
