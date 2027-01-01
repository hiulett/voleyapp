using Microsoft.EntityFrameworkCore;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Infrastructure.Notifications;

public sealed class NotificationService(VoleyDbContext db, IDateTimeProvider clock) : INotificationService
{
    public async Task NotifyUserAsync(
        Guid academyId,
        Guid userId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default)
    {
        if (dedupeKey is not null
            && await db.Notifications.AnyAsync(n => n.UserId == userId && n.DedupeKey == dedupeKey, cancellationToken))
        {
            return;
        }

        db.Notifications.Add(Notification.Create(academyId, userId, type, title, body, dataJson, dedupeKey, clock.UtcNow));
        await db.SaveChangesAsync(cancellationToken);
    }

    public async Task NotifyPlayerAsync(
        Guid academyId,
        Guid playerId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default)
    {
        var userIds = new HashSet<Guid>();

        var playerUserId = await db.Players
            .Where(p => p.Id == playerId)
            .Select(p => p.UserId)
            .FirstOrDefaultAsync(cancellationToken);
        if (playerUserId is not null)
        {
            userIds.Add(playerUserId.Value);
        }

        var guardianMembershipIds = await db.PlayerGuardians
            .Where(g => g.PlayerId == playerId && g.UnlinkedAt == null)
            .Select(g => g.GuardianMembershipId)
            .ToListAsync(cancellationToken);

        foreach (var userId in await db.Memberships
                     .Where(m => guardianMembershipIds.Contains(m.Id) && m.Status == MembershipStatus.Active)
                     .Select(m => m.UserId)
                     .ToListAsync(cancellationToken))
        {
            userIds.Add(userId);
        }

        foreach (var userId in userIds)
        {
            await NotifyUserAsync(academyId, userId, type, title, body, dataJson, dedupeKey, cancellationToken);
        }
    }

    public async Task NotifyTeamAsync(
        Guid academyId,
        Guid teamId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default)
    {
        var playerIds = await db.TeamPlayers
            .Where(tp => tp.TeamId == teamId && tp.LeftOn == null)
            .Select(tp => tp.PlayerId)
            .ToListAsync(cancellationToken);

        var userIds = new HashSet<Guid>();

        foreach (var userId in await db.Players
                     .Where(p => playerIds.Contains(p.Id) && p.UserId != null)
                     .Select(p => p.UserId!.Value)
                     .ToListAsync(cancellationToken))
        {
            userIds.Add(userId);
        }

        var guardianMembershipIds = await db.PlayerGuardians
            .Where(g => playerIds.Contains(g.PlayerId) && g.UnlinkedAt == null)
            .Select(g => g.GuardianMembershipId)
            .ToListAsync(cancellationToken);

        foreach (var userId in await db.Memberships
                     .Where(m => guardianMembershipIds.Contains(m.Id) && m.Status == MembershipStatus.Active)
                     .Select(m => m.UserId)
                     .ToListAsync(cancellationToken))
        {
            userIds.Add(userId);
        }

        foreach (var userId in userIds)
        {
            await NotifyUserAsync(academyId, userId, type, title, body, dataJson, dedupeKey, cancellationToken);
        }
    }

    public async Task NotifyTeamStaffAsync(
        Guid academyId,
        Guid teamId,
        string type,
        string title,
        string body,
        string? dataJson = null,
        string? dedupeKey = null,
        CancellationToken cancellationToken = default)
    {
        var staffMembershipIds = await db.TeamStaff
            .Where(s => s.TeamId == teamId && s.RemovedAt == null)
            .Select(s => s.MembershipId)
            .ToListAsync(cancellationToken);

        // Personal asignado al equipo + administradores de la academia (que también usan la app de cancha).
        var teamUserIds = await db.Memberships
            .Where(m => staffMembershipIds.Contains(m.Id) && m.Status == MembershipStatus.Active)
            .Select(m => m.UserId)
            .ToListAsync(cancellationToken);
        var adminUserIds = await db.Memberships
            .Where(m => m.AcademyId == academyId && m.Status == MembershipStatus.Active && m.Roles.Any(r => r.Role == Role.AcademyAdmin))
            .Select(m => m.UserId)
            .ToListAsync(cancellationToken);

        foreach (var userId in teamUserIds.Concat(adminUserIds).Distinct())
        {
            await NotifyUserAsync(academyId, userId, type, title, body, dataJson, dedupeKey, cancellationToken);
        }
    }
}
