using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Services;

/// <summary>
/// Contexto de la solicitud dentro de una academia: verifica la membresía activa, publica la academia
/// para las políticas RLS y expone comprobaciones de alcance (equipo, jugadora, tutoría).
/// </summary>
public sealed class AcademyContext(VoleyDbContext db, ITenantContext tenant)
{
    public Guid AcademyId { get; private set; }
    public Guid UserId { get; private set; }
    public Guid MembershipId { get; private set; }
    public string AcademyTimezone { get; private set; } = Academy.DefaultTimezone;
    public IReadOnlyList<Role> Roles { get; private set; } = [];

    public bool IsAdmin => Roles.Contains(Role.AcademyAdmin);
    public bool IsCoach => Roles.Contains(Role.Coach);
    public bool IsAssistant => Roles.Contains(Role.Assistant);
    public bool IsStaff => IsCoach || IsAssistant;
    public bool IsGuardian => Roles.Contains(Role.Guardian);
    public bool IsPlayer => Roles.Contains(Role.Player);

    public async Task LoadFromRequestAsync(Guid userId, HttpContext http, CancellationToken ct = default)
    {
        await LoadAsync(userId, http.AcademyId(), ct);
    }

    public async Task LoadAsync(Guid userId, Guid academyId, CancellationToken ct = default)
    {
        var academy = await db.Academies.AsNoTracking().FirstOrDefaultAsync(a => a.Id == academyId, ct)
            ?? throw new ApiException(404, "Academia no encontrada.");

        if (academy.Status != AcademyStatus.Active)
        {
            throw new ApiException(403, "La academia está suspendida.");
        }

        await EnterTenantAsync(academyId, ct);

        var membership = await db.Memberships
            .Include(m => m.Roles)
            .FirstOrDefaultAsync(m => m.AcademyId == academyId && m.UserId == userId, ct);

        if (membership is null || membership.Status != MembershipStatus.Active)
        {
            throw new ApiException(403, "No tienes acceso a esta academia.");
        }

        UserId = userId;
        AcademyId = academyId;
        AcademyTimezone = academy.Timezone;
        MembershipId = membership.Id;
        Roles = membership.Roles.Select(r => r.Role).ToList();
    }

    /// <summary>Equipos sobre los que el usuario tiene alcance de personal (todos para el administrador).</summary>
    public async Task<List<Guid>> GetStaffTeamIdsAsync(CancellationToken ct = default)
    {
        if (IsAdmin)
        {
            return await db.Teams.Where(t => t.IsActive).Select(t => t.Id).ToListAsync(ct);
        }

        if (!IsStaff)
        {
            return [];
        }

        return await db.TeamStaff
            .Where(s => s.MembershipId == MembershipId && s.RemovedAt == null)
            .Select(s => s.TeamId)
            .Distinct()
            .ToListAsync(ct);
    }

    /// <summary>Publica la academia en la sesión de PostgreSQL (para las políticas RLS).</summary>
    public async Task EnterTenantAsync(Guid academyId, CancellationToken ct = default)
    {
        tenant.SetAcademy(academyId);
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT set_config('app.academy_id', {academyId.ToString()}, false)", ct);
    }

    public void RequireAdmin()
    {
        if (!IsAdmin)
        {
            throw new ApiException(403, "Se requiere el rol de administrador de academia.");
        }
    }

    public void RequireAnyRole(params Role[] roles)
    {
        if (!Roles.Any(roles.Contains))
        {
            throw new ApiException(403, "No tienes permisos para esta operación.");
        }
    }

    /// <summary>El administrador siempre cubre; el personal solo sus equipos activos asignados.</summary>
    public async Task<bool> IsStaffOfTeamAsync(Guid teamId, CancellationToken ct = default)
    {
        if (IsAdmin)
        {
            return true;
        }

        if (!IsStaff)
        {
            return false;
        }

        return await db.TeamStaff.AnyAsync(
            s => s.TeamId == teamId && s.MembershipId == MembershipId && s.RemovedAt == null, ct);
    }

    /// <summary>¿El usuario es administrador o personal asignado al equipo activo de la jugadora?</summary>
    public async Task<bool> StaffCoversPlayerAsync(Guid playerId, CancellationToken ct = default)
    {
        if (IsAdmin)
        {
            return true;
        }

        if (!IsStaff)
        {
            return false;
        }

        return await (
            from tp in db.TeamPlayers
            join s in db.TeamStaff on tp.TeamId equals s.TeamId
            where tp.PlayerId == playerId && tp.LeftOn == null && s.MembershipId == MembershipId && s.RemovedAt == null
            select tp.Id).AnyAsync(ct);
    }

    public async Task<bool> IsGuardianOfAsync(Guid playerId, CancellationToken ct = default)
    {
        if (!IsGuardian)
        {
            return false;
        }

        return await db.PlayerGuardians.AnyAsync(
            g => g.PlayerId == playerId && g.GuardianMembershipId == MembershipId && g.UnlinkedAt == null, ct);
    }

    public async Task<bool> IsSelfPlayerAsync(Guid playerId, CancellationToken ct = default)
    {
        if (!IsPlayer)
        {
            return false;
        }

        return await db.Players.AnyAsync(p => p.Id == playerId && p.UserId == UserId, ct);
    }

    public async Task RequirePlatformAdminAsync(Guid userId, CancellationToken ct = default)
    {
        var ok = await db.Users.AnyAsync(u => u.Id == userId && u.IsActive && u.IsPlatformAdmin, ct);
        if (!ok)
        {
            throw new ApiException(403, "Se requiere el rol de administrador de plataforma.");
        }
    }

    /// <summary>Deja el alcance de usuario para políticas que dependen de <c>app.user_id</c> (login/invitaciones).</summary>
    public async Task SetUserScopeAsync(Guid userId, CancellationToken ct = default)
    {
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT set_config('app.user_id', {userId.ToString()}, false)", ct);
    }
}
