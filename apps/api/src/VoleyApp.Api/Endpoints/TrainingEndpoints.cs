using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record CreateChallengeDefinitionRequest(string Name, string? Description, string? Fundamental, int Attempts, string Protocol, string? Unit);

public sealed record ChallengeDefinitionDto(Guid Id, string Name, string? Description, string? Fundamental, int Attempts, string Protocol, string? Unit, bool IsActive);

public sealed record CreatePhysicalTestDefinitionRequest(string Name, string Protocol, string Unit, int? FrequencyMonths);

public sealed record PhysicalTestDefinitionDto(Guid Id, string Name, string Protocol, string Unit, int? FrequencyMonths, bool IsActive);

public sealed record CreatePhysicalTestResultRequest(Guid DefinitionId, decimal Value, DateOnly TestedOn, string? Notes);

public sealed record PhysicalTestResultDto(Guid Id, Guid PlayerId, Guid DefinitionId, string DefinitionName, string Unit, decimal Value, DateOnly TestedOn, string? Notes, DateTimeOffset CreatedAt);

public sealed record CreateCommentRequest(string Body, Guid? SessionId);

public sealed record CommentDto(Guid Id, Guid PlayerId, Guid? SessionId, Guid AuthorMembershipId, string Body, DateTimeOffset CreatedAt);

public static class TrainingEndpoints
{
    public static void MapTrainingEndpoints(this IEndpointRouteBuilder app)
    {
        var challenges = app.MapGroup("/api/v1/challenge-definitions").WithTags("Training").RequireAuthorization();
        challenges.MapGet("", ListChallenges);
        challenges.MapPost("", CreateChallenge);
        challenges.MapPatch("/{id:guid}", UpdateChallenge);
        challenges.MapDelete("/{id:guid}", DeactivateChallenge);

        var tests = app.MapGroup("/api/v1/physical-test-definitions").WithTags("Training").RequireAuthorization();
        tests.MapGet("", ListPhysicalTests);
        tests.MapPost("", CreatePhysicalTest);

        app.MapGet("/api/v1/players/{playerId:guid}/physical-tests", ListPlayerPhysicalTests).WithTags("Training").RequireAuthorization();
        app.MapPost("/api/v1/players/{playerId:guid}/physical-tests", CreatePlayerPhysicalTest).WithTags("Training").RequireAuthorization();

        app.MapGet("/api/v1/players/{playerId:guid}/comments", ListComments).WithTags("Players").RequireAuthorization();
        app.MapPost("/api/v1/players/{playerId:guid}/comments", CreateComment).WithTags("Players").RequireAuthorization();
        app.MapDelete("/api/v1/comments/{id:guid}", DeleteComment).WithTags("Players").RequireAuthorization();
    }

    private static async Task<IResult> ListChallenges(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff)
        {
            throw new ApiException(403, "No tienes permisos para ver los retos.");
        }

        var items = await db.ChallengeDefinitions.AsNoTracking()
            .OrderBy(c => c.Name)
            .Select(c => new ChallengeDefinitionDto(c.Id, c.Name, c.Description, c.Fundamental != null ? c.Fundamental.ToString() : null, c.Attempts, c.Protocol, c.Unit, c.IsActive))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreateChallenge(
        CreateChallengeDefinitionRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsCoach)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador pueden crear retos.");
        }

        Fundamental? fundamental = null;
        if (!string.IsNullOrWhiteSpace(req.Fundamental))
        {
            if (!Enum.TryParse<Fundamental>(req.Fundamental, ignoreCase: true, out var parsed))
            {
                throw new ApiException(400, "Fundamento inválido.");
            }

            fundamental = parsed;
        }

        ChallengeDefinition definition;
        try
        {
            definition = ChallengeDefinition.Create(ac.AcademyId, req.Name, req.Description, fundamental, req.Attempts, req.Protocol, req.Unit, DateTimeOffset.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del reto inválidos.", ex.Message);
        }

        db.ChallengeDefinitions.Add(definition);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/challenge-definitions/{definition.Id}", new ChallengeDefinitionDto(definition.Id, definition.Name, definition.Description, definition.Fundamental?.ToString(), definition.Attempts, definition.Protocol, definition.Unit, definition.IsActive));
    }

    private static Fundamental? ParseFundamental(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return null;
        }

        if (!Enum.TryParse<Fundamental>(value, ignoreCase: true, out var parsed) || !Enum.IsDefined(parsed))
        {
            throw new ApiException(400, "Fundamento inválido.");
        }

        return parsed;
    }

    private static ChallengeDefinitionDto ToChallengeDto(ChallengeDefinition c) =>
        new(c.Id, c.Name, c.Description, c.Fundamental?.ToString(), c.Attempts, c.Protocol, c.Unit, c.IsActive);

    private static async Task<IResult> UpdateChallenge(
        Guid id,
        CreateChallengeDefinitionRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsCoach)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador pueden editar retos.");
        }

        var existing = await db.ChallengeDefinitions.FirstOrDefaultAsync(c => c.Id == id && c.IsActive, ct)
            ?? throw new ApiException(404, "Reto no encontrado.");
        try
        {
            existing.Update(req.Name, req.Description, ParseFundamental(req.Fundamental), req.Attempts, req.Protocol, req.Unit, DateTimeOffset.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del reto inválidos.", ex.Message);
        }

        await db.SaveChangesAsync(ct);
        return Results.Ok(ToChallengeDto(existing));
    }

    private static async Task<IResult> DeactivateChallenge(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsCoach)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador pueden desactivar retos.");
        }

        var existing = await db.ChallengeDefinitions.FirstOrDefaultAsync(c => c.Id == id && c.IsActive, ct)
            ?? throw new ApiException(404, "Reto no encontrado.");
        existing.Deactivate();
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    private static async Task<IResult> ListPhysicalTests(
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsStaff && !ac.IsGuardian)
        {
            throw new ApiException(403, "No tienes permisos para ver las pruebas físicas.");
        }

        var items = await db.PhysicalTestDefinitions.AsNoTracking()
            .OrderBy(d => d.Name)
            .Select(d => new PhysicalTestDefinitionDto(d.Id, d.Name, d.Protocol, d.Unit, d.FrequencyMonths, d.IsActive))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreatePhysicalTest(
        CreatePhysicalTestDefinitionRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!ac.IsAdmin && !ac.IsCoach)
        {
            throw new ApiException(403, "Solo el administrador o el entrenador pueden crear pruebas físicas.");
        }

        PhysicalTestDefinition definition;
        try
        {
            definition = PhysicalTestDefinition.Create(ac.AcademyId, req.Name, req.Protocol, req.Unit, req.FrequencyMonths, DateTimeOffset.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos de la prueba inválidos.", ex.Message);
        }

        db.PhysicalTestDefinitions.Add(definition);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/physical-test-definitions/{definition.Id}", new PhysicalTestDefinitionDto(definition.Id, definition.Name, definition.Protocol, definition.Unit, definition.FrequencyMonths, definition.IsActive));
    }

    private static async Task RequirePlayerVisibleAsync(VoleyDbContext db, AcademyContext ac, Guid playerId, CancellationToken ct)
    {
        if (!await db.Players.AnyAsync(p => p.Id == playerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        var allowed = await ac.StaffCoversPlayerAsync(playerId, ct)
                      || await ac.IsGuardianOfAsync(playerId, ct)
                      || await ac.IsSelfPlayerAsync(playerId, ct);
        if (!allowed)
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }
    }

    private static async Task<IResult> ListPlayerPhysicalTests(
        Guid playerId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequirePlayerVisibleAsync(db, ac, playerId, ct);

        var items = await (
            from r in db.PhysicalTestResults.AsNoTracking()
            join d in db.PhysicalTestDefinitions.AsNoTracking() on r.DefinitionId equals d.Id
            where r.PlayerId == playerId
            orderby r.TestedOn descending
            select new PhysicalTestResultDto(r.Id, r.PlayerId, r.DefinitionId, d.Name, d.Unit, r.Value, r.TestedOn, r.Notes, r.CreatedAt)).ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreatePlayerPhysicalTest(
        Guid playerId,
        CreatePhysicalTestResultRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await db.Players.AnyAsync(p => p.Id == playerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        if (!await ac.StaffCoversPlayerAsync(playerId, ct))
        {
            throw new ApiException(403, "Solo el administrador o el personal asignado puede registrar pruebas físicas.");
        }

        var definition = await db.PhysicalTestDefinitions.AsNoTracking().FirstOrDefaultAsync(d => d.Id == req.DefinitionId, ct)
            ?? throw new ApiException(400, "Definición de prueba no encontrada.");
        if (await db.PhysicalTestResults.AnyAsync(r => r.PlayerId == playerId && r.DefinitionId == req.DefinitionId && r.TestedOn == req.TestedOn, ct))
        {
            throw new ApiException(409, "Ya existe un resultado de esa prueba para la jugadora en esa fecha.");
        }

        PhysicalTestResult result;
        try
        {
            result = PhysicalTestResult.Create(ac.AcademyId, playerId, req.DefinitionId, req.Value, req.TestedOn, req.Notes, ac.UserId, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del resultado inválidos.", ex.Message);
        }

        db.PhysicalTestResults.Add(result);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "physical_test.recorded", "physical_test_result", result.Id.ToString(),
            after: new { result.PlayerId, result.DefinitionId, result.Value, result.TestedOn },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Created(
            $"/api/v1/players/{playerId}/physical-tests/{result.Id}",
            new PhysicalTestResultDto(result.Id, playerId, result.DefinitionId, definition.Name, definition.Unit, result.Value, result.TestedOn, result.Notes, result.CreatedAt));
    }

    private static async Task<IResult> ListComments(
        Guid playerId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequirePlayerVisibleAsync(db, ac, playerId, ct);

        var items = await db.CoachComments.AsNoTracking()
            .Where(c => c.PlayerId == playerId && c.DeletedAt == null)
            .OrderByDescending(c => c.CreatedAt)
            .Select(c => new CommentDto(c.Id, c.PlayerId, c.SessionId, c.AuthorMembershipId, c.Body, c.CreatedAt))
            .ToListAsync(ct);
        return Results.Ok(items);
    }

    private static async Task<IResult> CreateComment(
        Guid playerId,
        CreateCommentRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        if (!await db.Players.AnyAsync(p => p.Id == playerId, ct))
        {
            throw new ApiException(404, "Jugadora no encontrada.");
        }

        if (!await ac.StaffCoversPlayerAsync(playerId, ct))
        {
            throw new ApiException(403, "Solo el administrador o el personal asignado puede comentar la ficha.");
        }

        if (req.SessionId is not null && !await db.Sessions.AnyAsync(s => s.Id == req.SessionId, ct))
        {
            throw new ApiException(400, "Sesión no encontrada.");
        }

        CoachComment comment;
        try
        {
            comment = CoachComment.Create(ac.AcademyId, playerId, req.SessionId, ac.MembershipId, req.Body, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Comentario inválido.", ex.Message);
        }

        db.CoachComments.Add(comment);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "comment.created", "coach_comment", comment.Id.ToString(),
            after: new { comment.PlayerId, comment.SessionId }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.Created($"/api/v1/players/{playerId}/comments/{comment.Id}", new CommentDto(comment.Id, comment.PlayerId, comment.SessionId, comment.AuthorMembershipId, comment.Body, comment.CreatedAt));
    }

    private static async Task<IResult> DeleteComment(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var comment = await db.CoachComments.FirstOrDefaultAsync(c => c.Id == id, ct)
            ?? throw new ApiException(404, "Comentario no encontrado.");
        if (comment.DeletedAt is not null)
        {
            throw new ApiException(409, "El comentario ya fue eliminado.");
        }

        var isAuthor = comment.AuthorMembershipId == ac.MembershipId;
        if (!(ac.IsAdmin || (await ac.StaffCoversPlayerAsync(comment.PlayerId, ct) && (isAuthor || ac.IsCoach))))
        {
            throw new ApiException(403, "No tienes permisos para eliminar el comentario.");
        }

        comment.Delete(clock.UtcNow);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "comment.deleted", "coach_comment", comment.Id.ToString(),
            after: new { comment.PlayerId }, ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }
}
