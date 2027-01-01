using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record NotificationDto(Guid Id, string Type, string Title, string Body, string? DataJson, DateTimeOffset CreatedAt, DateTimeOffset? ReadAt);

public static class NotificationEndpoints
{
    public static void MapNotificationEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/notifications").WithTags("Notifications").RequireAuthorization();
        group.MapGet("", List);
        group.MapGet("/wait", Wait);
        group.MapPost("/{id:guid}/read", MarkRead);
        group.MapPost("/read-all", MarkAllRead);
    }

    /// <summary>
    /// Long-poll de avisos: mantiene la petición hasta que aparezca un aviso nuevo para el usuario
    /// (o hasta 25 s). La app lo usa para mostrar los avisos al instante sin depender de FCM.
    /// Sin «after» responde de inmediato con la hora del servidor para iniciar el ciclo.
    /// </summary>
    private static async Task<IResult> Wait(
        DateTimeOffset? after,
        int? timeoutSeconds,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (after is null)
        {
            return Results.Ok(new { items = Array.Empty<NotificationDto>(), serverTime = clock.UtcNow });
        }

        var timeout = Math.Clamp(timeoutSeconds ?? 20, 1, 25);
        var deadline = DateTimeOffset.UtcNow.AddSeconds(timeout);
        while (true)
        {
            var items = await db.Notifications.AsNoTracking()
                .Where(n => n.UserId == ac.UserId && n.CreatedAt > after.Value)
                .OrderBy(n => n.CreatedAt)
                .Take(20)
                .Select(n => new NotificationDto(n.Id, n.Type, n.Title, n.Body, n.DataJson, n.CreatedAt, n.ReadAt))
                .ToListAsync(ct);
            if (items.Count > 0 || DateTimeOffset.UtcNow >= deadline)
            {
                return Results.Ok(new { items, serverTime = clock.UtcNow });
            }

            await Task.Delay(1000, ct);
        }
    }

    private static async Task<IResult> List(
        int? limit,
        bool? unreadOnly,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);

        var query = db.Notifications.AsNoTracking().Where(n => n.UserId == ac.UserId);
        if (unreadOnly == true)
        {
            query = query.Where(n => n.ReadAt == null);
        }

        var take = Math.Clamp(limit ?? 50, 1, 100);
        var items = await query.OrderByDescending(n => n.CreatedAt).Take(take)
            .Select(n => new NotificationDto(n.Id, n.Type, n.Title, n.Body, n.DataJson, n.CreatedAt, n.ReadAt))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> MarkRead(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var notification = await db.Notifications.FirstOrDefaultAsync(n => n.Id == id && n.UserId == ac.UserId, ct)
            ?? throw new ApiException(404, "Notificación no encontrada.");
        notification.MarkRead(clock.UtcNow);
        await db.SaveChangesAsync(ct);
        return Results.Ok(new NotificationDto(notification.Id, notification.Type, notification.Title, notification.Body, notification.DataJson, notification.CreatedAt, notification.ReadAt));
    }

    private static async Task<IResult> MarkAllRead(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var now = clock.UtcNow;
        var unread = await db.Notifications.Where(n => n.UserId == ac.UserId && n.ReadAt == null).ToListAsync(ct);
        foreach (var notification in unread)
        {
            notification.MarkRead(now);
        }

        await db.SaveChangesAsync(ct);
        return Results.Ok(new { marked = unread.Count });
    }
}
