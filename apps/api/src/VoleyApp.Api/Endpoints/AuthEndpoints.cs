using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record LoginRequest(string Email, string Password, string? DeviceId);

public sealed record RefreshRequest(string RefreshToken);

public sealed record LogoutRequest(string RefreshToken);

public sealed record MembershipDto(Guid AcademyId, string AcademyName, string AcademyStatus, string[] Roles);

public sealed record AuthResponse(
    string AccessToken,
    DateTimeOffset AccessTokenExpiresAt,
    string RefreshToken,
    Guid UserId,
    string FullName,
    string Email,
    bool IsPlatformAdmin,
    MembershipDto[] Memberships);

public sealed record TokenPairResponse(string AccessToken, DateTimeOffset AccessTokenExpiresAt, string RefreshToken);

public static class AuthEndpoints
{
    public static void MapAuthEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/v1/auth").WithTags("Auth");
        group.MapPost("/login", Login).RequireRateLimiting("auth").AllowAnonymous();
        group.MapPost("/refresh", Refresh).RequireRateLimiting("auth").AllowAnonymous();
        group.MapPost("/logout", Logout).RequireAuthorization();
    }

    internal static async Task<(string AccessToken, DateTimeOffset ExpiresAt, string RefreshToken)> IssueTokensAsync(
        VoleyDbContext db,
        IAuthTokenService tokens,
        AuthOptions options,
        IDateTimeProvider clock,
        User user,
        string? deviceId,
        CancellationToken ct)
    {
        var access = tokens.CreateAccessToken(user.Id);
        var refresh = tokens.GenerateOpaqueToken();
        var device = string.IsNullOrWhiteSpace(deviceId) ? "unknown" : deviceId.Trim();
        db.RefreshTokens.Add(RefreshToken.Create(
            user.Id,
            device,
            tokens.HashToken(refresh),
            clock.UtcNow.AddDays(options.RefreshTokenDays),
            clock.UtcNow));
        await db.SaveChangesAsync(ct);
        return (access.Token, access.ExpiresAt, refresh);
    }

    private static async Task<IResult> Login(
        LoginRequest req,
        VoleyDbContext db,
        IPasswordHasher hasher,
        IAuthTokenService tokens,
        AuthOptions options,
        IDateTimeProvider clock,
        AcademyContext ac,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(req.Email) || string.IsNullOrEmpty(req.Password))
        {
            throw new ApiException(400, "Correo y contraseña son obligatorios.");
        }

        var email = User.NormalizeEmail(req.Email);
        var user = await db.Users.FirstOrDefaultAsync(u => u.Email == email, ct);
        if (user is null || !user.IsActive || !hasher.Verify(req.Password, user.PasswordHash))
        {
            throw new ApiException(401, "Credenciales inválidas.");
        }

        await using var tx = await db.Database.BeginTransactionAsync(ct);

        // Permite leer las membresías propias del usuario bajo RLS (app.user_id), solo durante esta transacción.
        await ac.SetUserScopeAsync(user.Id, ct);
        var memberships = await db.Memberships
            .Include(m => m.Roles)
            .Where(m => m.UserId == user.Id && m.Status == MembershipStatus.Active)
            .ToListAsync(ct);
        var academyIds = memberships.Select(m => m.AcademyId).ToList();
        var academies = await db.Academies.AsNoTracking()
            .Where(a => academyIds.Contains(a.Id))
            .ToDictionaryAsync(a => a.Id, ct);

        await db.Database.ExecuteSqlInterpolatedAsync($"SELECT set_config('app.user_id', {string.Empty}, false)", ct);
        var (accessToken, expiresAt, refreshToken) = await IssueTokensAsync(db, tokens, options, clock, user, req.DeviceId, ct);

        await tx.CommitAsync(ct);

        var dtos = memberships
            .Select(m => new MembershipDto(
                m.AcademyId,
                academies.TryGetValue(m.AcademyId, out var academy) ? academy.Name : string.Empty,
                academy?.Status.ToString() ?? string.Empty,
                m.Roles.Select(r => r.Role.ToString()).ToArray()))
            .ToArray();

        return Results.Ok(new AuthResponse(
            accessToken, expiresAt, refreshToken,
            user.Id, user.FullName, user.Email, user.IsPlatformAdmin, dtos));
    }

    private static async Task<IResult> Refresh(
        RefreshRequest req,
        VoleyDbContext db,
        IAuthTokenService tokens,
        AuthOptions options,
        IDateTimeProvider clock,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(req.RefreshToken))
        {
            throw new ApiException(400, "El token de refresco es obligatorio.");
        }

        var hash = tokens.HashToken(req.RefreshToken);
        var existing = await db.RefreshTokens.FirstOrDefaultAsync(t => t.TokenHash == hash, ct);
        if (existing is null)
        {
            throw new ApiException(401, "Token de refresco inválido.");
        }

        if (existing.RevokedAt is not null)
        {
            // Reuso de un token revocado: se revocan todas las sesiones activas del usuario.
            var active = await db.RefreshTokens
                .Where(t => t.UserId == existing.UserId && t.RevokedAt == null)
                .ToListAsync(ct);
            foreach (var token in active)
            {
                token.Revoke(clock.UtcNow);
            }

            await db.SaveChangesAsync(ct);
            throw new ApiException(401, "Token de refresco reutilizado. Inicia sesión nuevamente.");
        }

        if (existing.ExpiresAt <= clock.UtcNow)
        {
            throw new ApiException(401, "Token de refresco expirado.");
        }

        var user = await db.Users.FirstOrDefaultAsync(u => u.Id == existing.UserId && u.IsActive, ct)
            ?? throw new ApiException(401, "Usuario no disponible.");

        var newRefresh = tokens.GenerateOpaqueToken();
        var newToken = RefreshToken.Create(
            user.Id,
            existing.DeviceId,
            tokens.HashToken(newRefresh),
            clock.UtcNow.AddDays(options.RefreshTokenDays),
            clock.UtcNow);

        db.RefreshTokens.Add(newToken);
        existing.Revoke(clock.UtcNow, newToken.Id);
        await db.SaveChangesAsync(ct);

        var access = tokens.CreateAccessToken(user.Id);
        return Results.Ok(new TokenPairResponse(access.Token, access.ExpiresAt, newRefresh));
    }

    private static async Task<IResult> Logout(
        LogoutRequest req,
        System.Security.Claims.ClaimsPrincipal principal,
        VoleyDbContext db,
        IAuthTokenService tokens,
        IDateTimeProvider clock,
        CancellationToken ct)
    {
        var userId = principal.UserId();
        if (!string.IsNullOrWhiteSpace(req.RefreshToken))
        {
            var hash = tokens.HashToken(req.RefreshToken);
            var token = await db.RefreshTokens.FirstOrDefaultAsync(t => t.TokenHash == hash && t.UserId == userId, ct);
            if (token is not null && token.RevokedAt is null)
            {
                token.Revoke(clock.UtcNow);
                await db.SaveChangesAsync(ct);
            }
        }

        return Results.NoContent();
    }
}
