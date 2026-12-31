using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using VoleyApp.Application.Abstractions;
using VoleyApp.Infrastructure.Auditing;
using VoleyApp.Infrastructure.Auth;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Time;

namespace VoleyApp.Infrastructure;

public static partial class DependencyInjection
{
    public static IServiceCollection AddInfrastructure(this IServiceCollection services, IConfiguration configuration)
    {
        var connectionString = ResolveConnectionString(configuration);

        services.AddSingleton<IDateTimeProvider, SystemDateTimeProvider>();
        services.AddSingleton<IPasswordHasher, Pbkdf2PasswordHasher>();
        services.AddScoped<IAuthTokenService>(sp => new JwtTokenService(
            sp.GetRequiredService<AuthOptions>(),
            sp.GetRequiredService<IDateTimeProvider>()));
        services.AddScoped<IAuditService, AuditService>();
        services.AddScoped<INotificationService, VoleyApp.Infrastructure.Notifications.NotificationService>();
        services.AddScoped<VoleyApp.Infrastructure.Progress.PlayerMetrics>();
        services.AddScoped<VoleyApp.Infrastructure.Progress.GoalEvaluator>();
        services.AddScoped<VoleyApp.Infrastructure.Progress.BadgeEvaluator>();
        services.AddScoped<VoleyApp.Infrastructure.Progress.PlayerOfWeekSuggester>();
        services.AddScoped<VoleyApp.Infrastructure.Fees.FeeAccounting>();
        services.AddScoped<VoleyApp.Infrastructure.Fees.FeeService>();
        services.AddScoped<TenantContext>();
        services.AddScoped<ITenantContext>(sp => sp.GetRequiredService<TenantContext>());
        services.AddScoped<TenantConnectionInterceptor>();

        services.AddDbContext<VoleyDbContext>((sp, options) =>
        {
            options.UseNpgsql(connectionString)
                   .UseSnakeCaseNamingConvention()
                   .AddInterceptors(sp.GetRequiredService<TenantConnectionInterceptor>());
        });

        return services;
    }

    /// <summary>Lee la sección <c>Auth</c> y expande marcadores <c>${VARIABLE}</c> del secreto JWT.</summary>
    public static AuthOptions LoadAuthOptions(IConfiguration configuration)
    {
        var options = configuration.GetSection("Auth").Get<AuthOptions>() ?? new AuthOptions();
        if (!string.IsNullOrWhiteSpace(options.JwtSecret))
        {
            options.JwtSecret = ExpandPlaceholders(options.JwtSecret);
        }

        return options;
    }

    /// <summary>
    /// Lee <c>ConnectionStrings:Default</c> (o la variable <c>VOLEY_DB_CONNECTION</c>) y expande
    /// marcadores <c>${VARIABLE}</c> desde el entorno. Falla al iniciar si falta un valor.
    /// </summary>
    public static string ResolveConnectionString(IConfiguration configuration)
    {
        var raw = configuration.GetConnectionString("Default");
        if (string.IsNullOrWhiteSpace(raw))
        {
            raw = Environment.GetEnvironmentVariable("VOLEY_DB_CONNECTION");
        }

        if (string.IsNullOrWhiteSpace(raw))
        {
            throw new InvalidOperationException(
                "Falta la cadena de conexión: configure ConnectionStrings__Default (o VOLEY_DB_CONNECTION).");
        }

        return ExpandPlaceholders(raw);
    }

    public static string ExpandPlaceholders(string raw) =>
        PlaceholderPattern().Replace(raw, match =>
        {
            var name = match.Groups[1].Value;
            var value = Environment.GetEnvironmentVariable(name);
            return value ?? throw new InvalidOperationException(
                $"La variable de entorno '{name}' referenciada en la configuración no está definida.");
        });

    [GeneratedRegex(@"\$\{([A-Z0-9_]+)\}")]
    private static partial Regex PlaceholderPattern();
}
