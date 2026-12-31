using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CategoryDto(Guid Id, string Name, int SortOrder, bool IsActive);

public sealed record CreateCategoryRequest(string Name, int SortOrder);

public sealed record TeamDto(Guid Id, Guid CategoryId, string Name, string SeasonLabel, bool IsActive);

public sealed record CreateTeamRequest(Guid CategoryId, string Name, string? SeasonLabel);

public sealed record TeamStaffDto(Guid Id, Guid TeamId, Guid MembershipId, string StaffRole, DateTimeOffset AssignedAt, DateTimeOffset? RemovedAt);

public sealed record AssignStaffRequest(Guid MembershipId, string StaffRole);

public static class StructureEndpoints
{
    public static void MapStructureEndpoints(this IEndpointRouteBuilder app)
    {
        var categories = app.MapGroup("/api/v1/categories").WithTags("Structure").RequireAuthorization();
        categories.MapGet("", ListCategories);
        categories.MapPost("", CreateCategory);

        var teams = app.MapGroup("/api/v1/teams").WithTags("Structure").RequireAuthorization();
        teams.MapGet("", ListTeams);
        teams.MapPost("", CreateTeam);
        teams.MapGet("/{teamId:guid}/staff", ListStaff);
        teams.MapPost("/{teamId:guid}/staff", AssignStaff);
        teams.MapDelete("/{teamId:guid}/staff/{staffId:guid}", RemoveStaff);
    }

    private static async Task<IResult> ListCategories(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var items = await db.Categories.AsNoTracking()
            .OrderBy(c => c.SortOrder).ThenBy(c => c.Name)
            .Select(c => new CategoryDto(c.Id, c.Name, c.SortOrder, c.IsActive))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreateCategory(
        CreateCategoryRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();
        if (string.IsNullOrWhiteSpace(req.Name))
        {
            throw new ApiException(400, "El nombre de la categoría es obligatorio.");
        }

        var name = req.Name.Trim();
        if (await db.Categories.AnyAsync(c => c.Name == name, ct))
        {
            throw new ApiException(409, "Ya existe una categoría con ese nombre en la academia.");
        }

        var category = Category.Create(ac.AcademyId, name, req.SortOrder, clock.UtcNow);
        db.Categories.Add(category);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "category.created", "category", category.Id.ToString(),
            after: new { category.Name, category.SortOrder }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/categories/{category.Id}", new CategoryDto(category.Id, category.Name, category.SortOrder, category.IsActive));
    }

    private static async Task<IResult> ListTeams(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        IQueryable<Team> query = db.Teams.AsNoTracking();
        if (!ac.IsAdmin)
        {
            var teamIds = new HashSet<Guid>();

            if (ac.IsStaff)
            {
                foreach (var id in await db.TeamStaff.Where(s => s.MembershipId == ac.MembershipId && s.RemovedAt == null).Select(s => s.TeamId).ToListAsync(ct))
                {
                    teamIds.Add(id);
                }
            }

            if (ac.IsGuardian)
            {
                var playerIds = await db.PlayerGuardians
                    .Where(g => g.GuardianMembershipId == ac.MembershipId && g.UnlinkedAt == null)
                    .Select(g => g.PlayerId).ToListAsync(ct);
                foreach (var id in await db.TeamPlayers.Where(tp => playerIds.Contains(tp.PlayerId) && tp.LeftOn == null).Select(tp => tp.TeamId).ToListAsync(ct))
                {
                    teamIds.Add(id);
                }
            }

            if (ac.IsPlayer)
            {
                var selfIds = await db.Players.Where(p => p.UserId == ac.UserId).Select(p => p.Id).ToListAsync(ct);
                foreach (var id in await db.TeamPlayers.Where(tp => selfIds.Contains(tp.PlayerId) && tp.LeftOn == null).Select(tp => tp.TeamId).ToListAsync(ct))
                {
                    teamIds.Add(id);
                }
            }

            query = query.Where(t => teamIds.Contains(t.Id));
        }

        var items = await query.OrderBy(t => t.Name)
            .Select(t => new TeamDto(t.Id, t.CategoryId, t.Name, t.SeasonLabel, t.IsActive))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreateTeam(
        CreateTeamRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();
        if (string.IsNullOrWhiteSpace(req.Name))
        {
            throw new ApiException(400, "El nombre del equipo es obligatorio.");
        }

        if (!await db.Categories.AnyAsync(c => c.Id == req.CategoryId, ct))
        {
            throw new ApiException(400, "Categoría no encontrada en la academia.");
        }

        var team = Team.Create(ac.AcademyId, req.CategoryId, req.Name, req.SeasonLabel ?? string.Empty, clock.UtcNow);
        db.Teams.Add(team);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "team.created", "team", team.Id.ToString(),
            after: new { team.Name, team.CategoryId, team.SeasonLabel }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/teams/{team.Id}", new TeamDto(team.Id, team.CategoryId, team.Name, team.SeasonLabel, team.IsActive));
    }

    private static async Task<IResult> ListStaff(
        Guid teamId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await ac.IsStaffOfTeamAsync(teamId, ct))
        {
            throw new ApiException(403, "No tienes acceso a este equipo.");
        }

        var items = await db.TeamStaff.AsNoTracking()
            .Where(s => s.TeamId == teamId)
            .OrderBy(s => s.AssignedAt)
            .Select(s => new TeamStaffDto(s.Id, s.TeamId, s.MembershipId, s.StaffRole.ToString(), s.AssignedAt, s.RemovedAt))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> AssignStaff(
        Guid teamId,
        AssignStaffRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        if (!await db.Teams.AnyAsync(t => t.Id == teamId, ct))
        {
            throw new ApiException(404, "Equipo no encontrado.");
        }

        var membership = await db.Memberships.Include(m => m.Roles).FirstOrDefaultAsync(m => m.Id == req.MembershipId, ct)
            ?? throw new ApiException(404, "Membresía no encontrada en la academia.");
        if (!membership.Roles.Any(r => r.Role is Role.Coach or Role.Assistant))
        {
            throw new ApiException(400, "El miembro indicado no tiene rol de entrenador ni asistente.");
        }

        if (!Enum.TryParse<StaffRole>(req.StaffRole, ignoreCase: true, out var staffRole))
        {
            throw new ApiException(400, "Rol de personal inválido. Use Coach o Assistant.");
        }

        if (await db.TeamStaff.AnyAsync(s => s.TeamId == teamId && s.MembershipId == req.MembershipId && s.RemovedAt == null, ct))
        {
            throw new ApiException(409, "El miembro ya está asignado a este equipo.");
        }

        var staff = TeamStaff.Assign(ac.AcademyId, teamId, req.MembershipId, staffRole, clock.UtcNow);
        db.TeamStaff.Add(staff);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "team_staff.assigned", "team_staff", staff.Id.ToString(),
            after: new { staff.TeamId, staff.MembershipId, StaffRole = staffRole.ToString() },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/teams/{teamId}/staff/{staff.Id}", new TeamStaffDto(staff.Id, staff.TeamId, staff.MembershipId, staff.StaffRole.ToString(), staff.AssignedAt, staff.RemovedAt));
    }

    private static async Task<IResult> RemoveStaff(
        Guid teamId,
        Guid staffId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        ac.RequireAdmin();

        var staff = await db.TeamStaff.FirstOrDefaultAsync(s => s.Id == staffId && s.TeamId == teamId, ct)
            ?? throw new ApiException(404, "Asignación no encontrada.");
        if (staff.RemovedAt is not null)
        {
            throw new ApiException(409, "La asignación ya fue retirada.");
        }

        staff.Remove(clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "team_staff.removed", "team_staff", staff.Id.ToString(),
            after: new { staff.TeamId, staff.MembershipId }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }
}
