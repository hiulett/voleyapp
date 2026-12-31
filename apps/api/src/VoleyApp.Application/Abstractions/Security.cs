namespace VoleyApp.Application.Abstractions;

public sealed class AuthOptions
{
    public string Issuer { get; set; } = "voleyapp";
    public string Audience { get; set; } = "voleyapp-api";
    public string JwtSecret { get; set; } = string.Empty;
    public int AccessTokenMinutes { get; set; } = 15;
    public int RefreshTokenDays { get; set; } = 30;
    public int InvitationExpiryDays { get; set; } = 7;
}

public readonly record struct AccessToken(string Token, DateTimeOffset ExpiresAt);

public interface IPasswordHasher
{
    string Hash(string password);

    bool Verify(string password, string hash);
}

public interface IAuthTokenService
{
    AccessToken CreateAccessToken(Guid userId);

    /// <summary>Token opaco aleatorio (refresh token o token de invitación).</summary>
    string GenerateOpaqueToken();

    /// <summary>SHA-256 en hexadecimal del token; es lo único que se persiste.</summary>
    string HashToken(string token);
}

public interface IAuditService
{
    Task LogAsync(
        Guid? academyId,
        Guid? actorUserId,
        Guid? actorMembershipId,
        string action,
        string entityType,
        string? entityId,
        object? before = null,
        object? after = null,
        string? ip = null,
        string? userAgent = null,
        CancellationToken cancellationToken = default);
}
