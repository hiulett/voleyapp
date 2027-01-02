using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.IdentityModel.Tokens;
using Scalar.AspNetCore;
using Serilog;
using Serilog.Events;
using VoleyApp.Api.Endpoints;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Infrastructure;
using VoleyApp.Infrastructure.Auth;
using VoleyApp.Infrastructure.Persistence;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddSerilog((_, configuration) => configuration
    .MinimumLevel.Information()
    .MinimumLevel.Override("Microsoft.AspNetCore", LogEventLevel.Warning)
    .Enrich.FromLogContext()
    .WriteTo.Console());

// Detrás de Traefik (Coolify): se confía en el proxy de la red interna para IP real y esquema.
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    options.KnownIPNetworks.Clear();
    options.KnownProxies.Clear();
});

var authOptions = DependencyInjection.LoadAuthOptions(builder.Configuration);
if (string.IsNullOrWhiteSpace(authOptions.JwtSecret) || authOptions.JwtSecret.Length < 32)
{
    throw new InvalidOperationException("Auth:JwtSecret es obligatorio y debe tener al menos 32 caracteres (variable VOLEY_JWT_SECRET).");
}

builder.Services.AddSingleton(authOptions);
builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddScoped<AcademyContext>();
builder.Services.AddProblemDetails();
builder.Services.AddOpenApi();

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidIssuer = authOptions.Issuer,
            ValidAudience = authOptions.Audience,
            IssuerSigningKey = JwtTokenService.CreateSigningKey(authOptions.JwtSecret),
            ValidateIssuer = true,
            ValidateAudience = true,
            ValidateIssuerSigningKey = true,
            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromSeconds(30)
        };
    });
builder.Services.AddAuthorization();

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("auth", context =>
    {
        var key = context.Connection.RemoteIpAddress?.ToString() ?? "unknown";
        return RateLimitPartition.GetFixedWindowLimiter(key, _ => new FixedWindowRateLimiterOptions
        {
            PermitLimit = 20,
            Window = TimeSpan.FromMinutes(1),
            QueueLimit = 0
        });
    });
});

builder.Services.AddHealthChecks()
    .AddDbContextCheck<VoleyDbContext>("postgres", tags: ["ready"]);

var app = builder.Build();

app.UseForwardedHeaders();

app.UseExceptionHandler(errorApp => errorApp.Run(async context =>
{
    var error = context.Features.Get<IExceptionHandlerFeature>()?.Error;
    if (error is ApiException api)
    {
        context.Response.StatusCode = api.StatusCode;
        await Results.Problem(title: api.Title, detail: api.Detail, statusCode: api.StatusCode).ExecuteAsync(context);
        return;
    }

    var logger = context.RequestServices.GetRequiredService<ILoggerFactory>().CreateLogger("VoleyApp.Api");
    logger.LogError(error, "Error no controlado en {Method} {Path}", context.Request.Method, context.Request.Path);
    context.Response.StatusCode = StatusCodes.Status500InternalServerError;
    await Results.Problem(title: "Error interno del servidor", statusCode: StatusCodes.Status500InternalServerError).ExecuteAsync(context);
}));

app.UseStatusCodePages();
app.UseRateLimiter();
app.UseAuthentication();
app.UseAuthorization();

app.MapOpenApi();
if (app.Environment.IsDevelopment())
{
    app.MapScalarApiReference();
}

app.MapGet("/health/live", () => Results.Ok(new
{
    status = "live",
    service = "voleyapp-api",
    timestamp = DateTimeOffset.UtcNow
}));

app.MapHealthChecks("/health/ready", new HealthCheckOptions
{
    Predicate = registration => registration.Tags.Contains("ready"),
    ResponseWriter = async (context, report) =>
    {
        context.Response.ContentType = "application/json";
        await context.Response.WriteAsJsonAsync(new
        {
            status = report.Status.ToString().ToLowerInvariant(),
            checks = report.Entries.Select(entry => new
            {
                name = entry.Key,
                status = entry.Value.Status.ToString().ToLowerInvariant()
            })
        });
    }
});

app.MapGet("/api/v1/meta", () => Results.Ok(new MetaResponse(
        "VoleyApp API",
        typeof(Program).Assembly.GetName().Version?.ToString() ?? "0.0.0",
        app.Environment.EnvironmentName)))
    .WithName("GetApiMeta")
    .WithTags("Meta");

app.MapAuthEndpoints();
app.MapInvitationEndpoints();
app.MapPlatformEndpoints();
app.MapStructureEndpoints();
app.MapPlayerEndpoints();
app.MapDataRequestEndpoints();
app.MapAuditEndpoints();
app.MapCalendarEndpoints();
app.MapSessionEndpoints();
app.MapMatchEndpoints();
app.MapStatsEndpoints();
app.MapTrainingEndpoints();
app.MapSyncEndpoints();
app.MapGoalEndpoints();
app.MapBadgeEndpoints();
app.MapPlayerOfWeekEndpoints();
app.MapNotificationEndpoints();
app.MapFeeEndpoints();
app.MapExportEndpoints();
app.MapPlanningEndpoints();
app.MapInventoryEndpoints();

app.Run();

internal sealed record MetaResponse(string Name, string Version, string Environment);

public partial class Program;
