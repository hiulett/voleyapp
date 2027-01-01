using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateEventRequest(
    Guid TeamId,
    string Type,
    string Title,
    string? Location,
    DateTimeOffset StartsAt,
    DateTimeOffset EndsAt,
    string? RecurrenceType,
    int[]? RecurrenceDays,
    DateOnly? RecurrenceUntil,
    Guid? PlanId = null);

public sealed record UpdateEventRequest(
    string Type,
    string Title,
    string? Location,
    DateTimeOffset StartsAt,
    DateTimeOffset EndsAt,
    string? RecurrenceType,
    int[]? RecurrenceDays,
    DateOnly? RecurrenceUntil,
    Guid? PlanId);

public sealed record OccurrenceDto(
    Guid Id,
    Guid EventId,
    Guid TeamId,
    string Type,
    string Title,
    string? Location,
    DateTimeOffset StartsAt,
    DateTimeOffset EndsAt,
    string Status,
    string? ChangeReason,
    Guid? SessionId,
    long Version,
    Guid? PlanId = null);

public sealed record RescheduleOccurrenceRequest(DateTimeOffset StartsAt, DateTimeOffset EndsAt, string Reason);

public sealed record CancelOccurrenceRequest(string? Reason);

public sealed record CreateAbsenceNoticeRequest(Guid PlayerId, string? Reason);

public sealed record AbsenceNoticeDto(Guid Id, Guid OccurrenceId, Guid PlayerId, string? Reason, Guid CreatedByUserId, DateTimeOffset CreatedAt);

public static class CalendarEndpoints
{
    private const int RecurrenceHorizonDays = 84; // 12 semanas

    public static void MapCalendarEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/v1/calendar", ListCalendar).WithTags("Calendar").RequireAuthorization();
        app.MapPost("/api/v1/events", CreateEvent).WithTags("Calendar").RequireAuthorization();
        app.MapPatch("/api/v1/events/{id:guid}", UpdateEvent).WithTags("Calendar").RequireAuthorization();
        app.MapDelete("/api/v1/events/{id:guid}", CancelEvent).WithTags("Calendar").RequireAuthorization();
        app.MapPost("/api/v1/occurrences/{id:guid}/cancel", CancelOccurrence).WithTags("Calendar").RequireAuthorization();
        app.MapPost("/api/v1/occurrences/{id:guid}/reschedule", RescheduleOccurrence).WithTags("Calendar").RequireAuthorization();
        app.MapGet("/api/v1/occurrences/{id:guid}/absence-notices", ListAbsenceNotices).WithTags("Calendar").RequireAuthorization();
        app.MapPost("/api/v1/occurrences/{id:guid}/absence-notices", CreateAbsenceNotice).WithTags("Calendar").RequireAuthorization();
    }

    private static async Task<IResult> ListCalendar(
        DateTimeOffset? from,
        DateTimeOffset? to,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var fromValue = from ?? clock.UtcNow.AddDays(-7);
        var toValue = to ?? clock.UtcNow.AddDays(28);

        IQueryable<EventOccurrence> query = db.EventOccurrences.AsNoTracking()
            .Where(o => o.StartsAt >= fromValue && o.StartsAt <= toValue);

        if (!ac.IsAdmin)
        {
            var teamIds = await ac.GetStaffTeamIdsAsync(ct);
            var linked = new HashSet<Guid>(teamIds);

            if (ac.IsGuardian)
            {
                var playerIds = await db.PlayerGuardians
                    .Where(g => g.GuardianMembershipId == ac.MembershipId && g.UnlinkedAt == null)
                    .Select(g => g.PlayerId).ToListAsync(ct);
                foreach (var id in await db.TeamPlayers.Where(tp => playerIds.Contains(tp.PlayerId) && tp.LeftOn == null).Select(tp => tp.TeamId).ToListAsync(ct))
                {
                    linked.Add(id);
                }
            }

            if (ac.IsPlayer)
            {
                var selfIds = await db.Players.Where(p => p.UserId == ac.UserId).Select(p => p.Id).ToListAsync(ct);
                foreach (var id in await db.TeamPlayers.Where(tp => selfIds.Contains(tp.PlayerId) && tp.LeftOn == null).Select(tp => tp.TeamId).ToListAsync(ct))
                {
                    linked.Add(id);
                }
            }

            query = query.Where(o => linked.Contains(o.TeamId));
        }

        var rows = await (
            from o in query
            join e in db.Events.AsNoTracking() on o.EventId equals e.Id
            join s in db.Sessions.AsNoTracking().Where(x => x.OccurrenceId != null) on o.Id equals s.OccurrenceId into sessions
            from s in sessions.DefaultIfEmpty()
            orderby o.StartsAt
            select new OccurrenceDto(
                o.Id, o.EventId, o.TeamId, e.Type.ToString(), e.Title, o.Location ?? e.Location,
                o.StartsAt, o.EndsAt, o.Status.ToString(), o.ChangeReason, s != null ? s.Id : (Guid?)null, o.Version, e.PlanId))
            .ToListAsync(ct);

        return Results.Ok(rows);
    }

    private static async Task<IResult> CreateEvent(
        CreateEventRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var teams = await ac.GetStaffTeamIdsAsync(ct);
        if (!teams.Contains(req.TeamId))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        if (!Enum.TryParse<EventType>(req.Type, ignoreCase: true, out var eventType))
        {
            throw new ApiException(400, "Tipo de evento inválido. Use Practice, Match, Event, Training, Individual o MeasurableChallenge.");
        }

        var recurrenceType = RecurrenceType.None;
        if (!string.IsNullOrWhiteSpace(req.RecurrenceType)
            && !Enum.TryParse<RecurrenceType>(req.RecurrenceType, ignoreCase: true, out recurrenceType))
        {
            throw new ApiException(400, "Tipo de repetición inválido. Use None o Weekly.");
        }

        if (req.PlanId is not null)
        {
            await ValidatePlanForTeamAsync(db, ac, req.PlanId.Value, req.TeamId, ct);
        }

        var now = clock.UtcNow;
        var tz = TimeZoneInfo.FindSystemTimeZoneById(ac.AcademyTimezone);

        Event evt;
        try
        {
            evt = Event.Create(
                ac.AcademyId, req.TeamId, eventType, req.Title, req.Location,
                req.StartsAt, req.EndsAt, recurrenceType, req.RecurrenceDays, req.RecurrenceUntil, ac.UserId, now, req.PlanId);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del evento inválidos.", ex.Message);
        }

        db.Events.Add(evt);

        var occurrences = BuildOccurrences(evt, tz, now);
        db.EventOccurrences.AddRange(occurrences);

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "event.created", "event", evt.Id.ToString(),
            after: new { evt.Title, Type = eventType.ToString(), evt.TeamId, evt.StartsAt, Recurrence = recurrenceType.ToString(), Occurrences = occurrences.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Created($"/api/v1/events/{evt.Id}", new
        {
            id = evt.Id,
            evt.TeamId,
            type = eventType.ToString(),
            evt.Title,
            evt.StartsAt,
            evt.EndsAt,
            recurrenceType = recurrenceType.ToString(),
            occurrenceCount = occurrences.Count,
            occurrences = occurrences.OrderBy(o => o.StartsAt).Select(o => new { o.Id, o.StartsAt, o.EndsAt })
        });
    }

    private static async Task ValidatePlanForTeamAsync(VoleyDbContext db, AcademyContext ac, Guid planId, Guid teamId, CancellationToken ct)
    {
        var plan = await db.TrainingPlans.AsNoTracking().FirstOrDefaultAsync(p => p.Id == planId && p.IsActive && p.AcademyId == ac.AcademyId, ct)
            ?? throw new ApiException(400, "El plan indicado no existe o está inactivo.");
        if (plan.TeamId is not null && plan.TeamId != teamId)
        {
            throw new ApiException(400, "El plan indicado pertenece a otro equipo.");
        }
    }

    private static async Task<Event> LoadEventForScheduleAsync(VoleyDbContext db, AcademyContext ac, Guid eventId, CancellationToken ct)
    {
        var evt = await db.Events.FirstOrDefaultAsync(e => e.Id == eventId && e.Status == EventStatus.Active, ct)
            ?? throw new ApiException(404, "Evento no encontrado.");
        if (!ac.IsAdmin && !(ac.IsCoach && await ac.IsStaffOfTeamAsync(evt.TeamId, ct)))
        {
            throw new ApiException(403, "Solo el administrador o el entrenador del equipo pueden editar el horario.");
        }

        return evt;
    }

    /// <summary>Edita un evento/horario: cancela las ocurrencias futuras programadas y genera las nuevas.</summary>
    private static async Task<IResult> UpdateEvent(
        Guid id,
        UpdateEventRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var evt = await LoadEventForScheduleAsync(db, ac, id, ct);

        if (!Enum.TryParse<EventType>(req.Type, ignoreCase: true, out var eventType))
        {
            throw new ApiException(400, "Tipo de evento inválido. Use Practice, Match, Event, Training, Individual o MeasurableChallenge.");
        }

        var recurrenceType = RecurrenceType.None;
        if (!string.IsNullOrWhiteSpace(req.RecurrenceType)
            && !Enum.TryParse<RecurrenceType>(req.RecurrenceType, ignoreCase: true, out recurrenceType))
        {
            throw new ApiException(400, "Tipo de repetición inválido. Use None o Weekly.");
        }

        if (req.PlanId is not null)
        {
            await ValidatePlanForTeamAsync(db, ac, req.PlanId.Value, evt.TeamId, ct);
        }

        var now = clock.UtcNow;
        var tz = TimeZoneInfo.FindSystemTimeZoneById(ac.AcademyTimezone);
        try
        {
            evt.Update(eventType, req.Title, req.Location, req.StartsAt, req.EndsAt, recurrenceType, req.RecurrenceDays, req.RecurrenceUntil, req.PlanId, now);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del evento inválidos.", ex.Message);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        var future = await db.EventOccurrences
            .Where(o => o.EventId == evt.Id && o.StartsAt >= now)
            .ToListAsync(ct);
        var futureIds = future.Select(o => o.Id).ToList();
        var linkedIds = futureIds.Count == 0
            ? []
            : await db.Sessions.Where(s => s.OccurrenceId != null && futureIds.Contains(s.OccurrenceId.Value))
                .Select(s => s.OccurrenceId!.Value).ToListAsync(ct);
        var linkedSet = linkedIds.ToHashSet();

        // Las ocurrencias futuras programadas sin sesión se reemplazan por las nuevas según el horario editado.
        // Las que ya tienen una sesión creada se conservan (canceladas) y bloquean su fecha original
        // (índice único por evento + fecha original), igual que las ya canceladas o reprogramadas.
        var toDelete = future
            .Where(o => o.Status == OccurrenceStatus.Scheduled && !linkedSet.Contains(o.Id))
            .ToList();
        var kept = future.Where(o => !(o.Status == OccurrenceStatus.Scheduled && !linkedSet.Contains(o.Id))).ToList();
        db.EventOccurrences.RemoveRange(toDelete);
        foreach (var occurrence in kept.Where(o => o.Status == OccurrenceStatus.Scheduled))
        {
            occurrence.Cancel("Horario actualizado", now);
        }

        var deleteIds = toDelete.Select(o => o.Id).ToHashSet();
        var takenStarts = (await db.EventOccurrences.AsNoTracking()
                .Where(o => o.EventId == evt.Id && o.OriginallyStartsAt >= now && !deleteIds.Contains(o.Id))
                .Select(o => o.OriginallyStartsAt)
                .ToListAsync(ct))
            .ToHashSet();
        var created = BuildOccurrences(evt, tz, now)
            .Where(o => o.StartsAt >= now && !takenStarts.Contains(o.OriginallyStartsAt))
            .ToList();
        db.EventOccurrences.AddRange(created);

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "event.updated", "event", evt.Id.ToString(),
            after: new { evt.Title, Type = eventType.ToString(), evt.StartsAt, evt.EndsAt, evt.PlanId, ReplacedFuture = toDelete.Count, KeptFuture = kept.Count, NewOccurrences = created.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        return Results.Ok(new
        {
            id = evt.Id,
            evt.TeamId,
            type = eventType.ToString(),
            evt.Title,
            evt.StartsAt,
            evt.EndsAt,
            evt.PlanId,
            recurrenceType = recurrenceType.ToString(),
            occurrenceCount = created.Count
        });
    }

    /// <summary>Quita una franja del horario: cancela el evento y sus ocurrencias futuras programadas.</summary>
    private static async Task<IResult> CancelEvent(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var evt = await LoadEventForScheduleAsync(db, ac, id, ct);
        var now = clock.UtcNow;
        evt.Cancel(now);

        var future = await db.EventOccurrences
            .Where(o => o.EventId == evt.Id && o.Status == OccurrenceStatus.Scheduled && o.StartsAt >= now)
            .ToListAsync(ct);
        foreach (var occurrence in future)
        {
            occurrence.Cancel("Horario eliminado", now);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "event.cancelled", "event", evt.Id.ToString(),
            after: new { evt.Title, CancelledFuture = future.Count },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    /// <summary>Genera la ocurrencia inicial y, si es semanal, las siguientes hasta el fin o el horizonte de 12 semanas.</summary>
    private static List<EventOccurrence> BuildOccurrences(Event evt, TimeZoneInfo tz, DateTimeOffset now)
    {
        var list = new List<EventOccurrence>
        {
            EventOccurrence.Create(evt.AcademyId, evt.Id, evt.TeamId, evt.StartsAt, evt.EndsAt, evt.Location, now)
        };

        if (evt.RecurrenceType != RecurrenceType.Weekly || evt.RecurrenceUntil is null)
        {
            return list;
        }

        var days = evt.GetRecurrenceDays().ToHashSet();
        var localStart = TimeZoneInfo.ConvertTime(evt.StartsAt, tz);
        var startDate = DateOnly.FromDateTime(localStart.DateTime);
        var lastDate = evt.RecurrenceUntil.Value < startDate.AddDays(RecurrenceHorizonDays)
            ? evt.RecurrenceUntil.Value
            : startDate.AddDays(RecurrenceHorizonDays);
        var localTimeOfDay = localStart.TimeOfDay;
        var duration = evt.EndsAt - evt.StartsAt;

        for (var date = startDate.AddDays(1); date <= lastDate; date = date.AddDays(1))
        {
            var isoDay = ((int)date.DayOfWeek + 6) % 7 + 1; // lunes = 1 … domingo = 7
            if (!days.Contains(isoDay))
            {
                continue;
            }

            var localDateTime = date.ToDateTime(TimeOnly.FromTimeSpan(localTimeOfDay));
            var offset = tz.GetUtcOffset(localDateTime);
            var startsAt = new DateTimeOffset(localDateTime, offset).ToUniversalTime();
            list.Add(EventOccurrence.Create(evt.AcademyId, evt.Id, evt.TeamId, startsAt, startsAt + duration, evt.Location, now));
        }

        return list;
    }

    private static async Task<IResult> CancelOccurrence(
        Guid id,
        CancelOccurrenceRequest? req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var occurrence = await db.EventOccurrences.FirstOrDefaultAsync(o => o.Id == id, ct)
            ?? throw new ApiException(404, "Ocurrencia no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(occurrence.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        if (occurrence.Status == OccurrenceStatus.Cancelled)
        {
            throw new ApiException(409, "La ocurrencia ya está cancelada.");
        }

        occurrence.Cancel(req?.Reason, clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "occurrence.cancelled", "event_occurrence", occurrence.Id.ToString(),
            after: new { occurrence.StartsAt, occurrence.ChangeReason },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(ToDto(occurrence));
    }

    private static async Task<IResult> RescheduleOccurrence(
        Guid id,
        RescheduleOccurrenceRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var occurrence = await db.EventOccurrences.FirstOrDefaultAsync(o => o.Id == id, ct)
            ?? throw new ApiException(404, "Ocurrencia no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(occurrence.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        var before = new { occurrence.StartsAt, occurrence.EndsAt };
        try
        {
            occurrence.Reschedule(req.StartsAt, req.EndsAt, req.Reason, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos inválidos.", ex.Message);
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }

        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "occurrence.rescheduled", "event_occurrence", occurrence.Id.ToString(),
            before: before, after: new { occurrence.StartsAt, occurrence.EndsAt, occurrence.ChangeReason },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Ok(ToDto(occurrence));
    }

    private static async Task<IResult> ListAbsenceNotices(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var occurrence = await db.EventOccurrences.AsNoTracking().FirstOrDefaultAsync(o => o.Id == id, ct)
            ?? throw new ApiException(404, "Ocurrencia no encontrada.");
        if (!await ac.IsStaffOfTeamAsync(occurrence.TeamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }

        var items = await db.AbsenceNotices.AsNoTracking()
            .Where(n => n.OccurrenceId == id)
            .OrderBy(n => n.CreatedAt)
            .Select(n => new AbsenceNoticeDto(n.Id, n.OccurrenceId, n.PlayerId, n.Reason, n.CreatedByUserId, n.CreatedAt))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreateAbsenceNotice(
        Guid id,
        CreateAbsenceNoticeRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        INotificationService notifications, IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var occurrence = await db.EventOccurrences.FirstOrDefaultAsync(o => o.Id == id, ct)
            ?? throw new ApiException(404, "Ocurrencia no encontrada.");
        if (occurrence.Status == OccurrenceStatus.Cancelled)
        {
            throw new ApiException(409, "La ocurrencia está cancelada.");
        }

        var isStaff = await ac.IsStaffOfTeamAsync(occurrence.TeamId, ct);
        var isGuardian = await ac.IsGuardianOfAsync(req.PlayerId, ct);
        if (!isStaff && !isGuardian)
        {
            throw new ApiException(403, "Solo el acudiente de la jugadora o el personal del equipo puede avisar la ausencia.");
        }

        var inTeam = await db.TeamPlayers.AnyAsync(tp => tp.PlayerId == req.PlayerId && tp.TeamId == occurrence.TeamId && tp.LeftOn == null, ct);
        if (!inTeam)
        {
            throw new ApiException(400, "La jugadora no pertenece al equipo de la ocurrencia.");
        }

        var notice = AbsenceNotice.Create(ac.AcademyId, id, req.PlayerId, req.Reason, ac.UserId, clock.UtcNow);
        db.AbsenceNotices.Add(notice);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "absence_notice.created", "absence_notice", notice.Id.ToString(),
            after: new { notice.OccurrenceId, notice.PlayerId }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        // Aviso al instante al personal del equipo cuando la ausencia la registra el acudiente (no el propio personal).
        if (!isStaff)
        {
            var playerName = await db.Players.AsNoTracking().Where(p => p.Id == req.PlayerId).Select(p => p.FullName).FirstOrDefaultAsync(ct) ?? "Una jugadora";
            var reason = string.IsNullOrWhiteSpace(notice.Reason) ? "sin motivo indicado" : notice.Reason;
            await notifications.NotifyTeamStaffAsync(
                ac.AcademyId, occurrence.TeamId, "absence_notice", "Ausencia avisada",
                $"{playerName}: no asistirá ({reason}).",
                System.Text.Json.JsonSerializer.Serialize(new { occurrenceId = occurrence.Id, playerId = req.PlayerId }),
                dedupeKey: $"absence:{notice.Id}", cancellationToken: ct);
        }

        return Results.Created($"/api/v1/occurrences/{id}/absence-notices/{notice.Id}", new AbsenceNoticeDto(notice.Id, notice.OccurrenceId, notice.PlayerId, notice.Reason, notice.CreatedByUserId, notice.CreatedAt));
    }

    private static OccurrenceDto ToDto(EventOccurrence o) => new(
        o.Id, o.EventId, o.TeamId, string.Empty, string.Empty, o.Location,
        o.StartsAt, o.EndsAt, o.Status.ToString(), o.ChangeReason, null, o.Version);
}
