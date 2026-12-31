using System.Security.Claims;

namespace VoleyApp.Api.Http;

public static class ApiHttp
{
    public const string AcademyHeader = "X-Academy-Id";

    /// <summary>Identificador del usuario autenticado (claim <c>sub</c> del JWT).</summary>
    public static Guid UserId(this ClaimsPrincipal user)
    {
        var raw = user.FindFirst("sub")?.Value;
        if (!Guid.TryParse(raw, out var id))
        {
            throw new ApiException(401, "Sesión inválida o ausente.");
        }

        return id;
    }

    /// <summary>Academia activa indicada por la solicitud; el servidor verifica la membresía y los permisos.</summary>
    public static Guid AcademyId(this HttpContext http)
    {
        var raw = http.Request.Headers[AcademyHeader].FirstOrDefault();
        if (!Guid.TryParse(raw, out var id))
        {
            throw new ApiException(400, "Falta el encabezado X-Academy-Id o no es un UUID válido.");
        }

        return id;
    }

    public static string? ClientIp(this HttpContext http) => http.Connection.RemoteIpAddress?.ToString();

    public static string? UserAgent(this HttpContext http) => http.Request.Headers.UserAgent.FirstOrDefault();
}
