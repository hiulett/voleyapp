using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Microsoft.IdentityModel.Tokens;
using VoleyApp.Application.Abstractions;

namespace VoleyApp.Infrastructure.Auth;

public sealed class JwtTokenService(AuthOptions options, IDateTimeProvider clock) : IAuthTokenService
{
    public AccessToken CreateAccessToken(Guid userId)
    {
        if (string.IsNullOrWhiteSpace(options.JwtSecret) || options.JwtSecret.Length < 32)
        {
            throw new InvalidOperationException("Auth:JwtSecret es obligatorio y debe tener al menos 32 caracteres.");
        }

        var now = clock.UtcNow;
        var expiresAt = now.AddMinutes(options.AccessTokenMinutes);

        var credentials = new SigningCredentials(CreateSigningKey(options.JwtSecret), SecurityAlgorithms.HmacSha256);
        var token = new JwtSecurityToken(
            issuer: options.Issuer,
            audience: options.Audience,
            claims:
            [
                new Claim(JwtRegisteredClaimNames.Sub, userId.ToString()),
                new Claim(JwtRegisteredClaimNames.Jti, Guid.NewGuid().ToString("N"))
            ],
            notBefore: now.UtcDateTime,
            expires: expiresAt.UtcDateTime,
            signingCredentials: credentials);

        return new AccessToken(new JwtSecurityTokenHandler().WriteToken(token), expiresAt);
    }

    public string GenerateOpaqueToken()
    {
        var bytes = RandomNumberGenerator.GetBytes(32);
        return Base64UrlEncoder.Encode(bytes);
    }

    public string HashToken(string token)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(token));
        return Convert.ToHexStringLower(hash);
    }

    public static SymmetricSecurityKey CreateSigningKey(string secret) =>
        new(Encoding.UTF8.GetBytes(secret));
}
