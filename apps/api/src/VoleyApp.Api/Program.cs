using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.AspNetCore.HttpOverrides;
using Scalar.AspNetCore;
using Serilog;
using Serilog.Events;
using VoleyApp.Infrastructure;
using VoleyApp.Infrastructure.Persistence;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddSerilog((_, configuration) => configuration
    .MinimumLevel.Information()
    .MinimumLevel.Override("Microsoft.AspNetCore", LogEventLevel.Warning)
    .Enrich.FromLogContext()
    .WriteTo.Console());

builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddProblemDetails();
builder.Services.AddOpenApi();
builder.Services.AddHealthChecks()
    .AddDbContextCheck<VoleyDbContext>("postgres", tags: ["ready"]);

var app = builder.Build();

// Detrás de Traefik (Coolify): respeta X-Forwarded-For/Proto para IPs de auditoría y URLs absolutas.
app.UseForwardedHeaders(new ForwardedHeadersOptions
{
    ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto
});

app.UseExceptionHandler();
app.UseStatusCodePages();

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

app.Run();

internal sealed record MetaResponse(string Name, string Version, string Environment);

public partial class Program;
