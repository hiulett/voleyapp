namespace VoleyApp.Api.Http;

/// <summary>Error de negocio o de permisos con código HTTP; el middleware lo traduce a ProblemDetails.</summary>
public sealed class ApiException(int statusCode, string title, string? detail = null) : Exception(detail ?? title)
{
    public int StatusCode { get; } = statusCode;
    public string Title { get; } = title;
    public string? Detail { get; } = detail;
}
