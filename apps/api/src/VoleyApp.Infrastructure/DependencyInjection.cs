using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using VoleyApp.Application.Abstractions;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Infrastructure.Time;

namespace VoleyApp.Infrastructure;

public static partial class DependencyInjection
{
    public static IServiceCollection AddInfrastructure(this IServiceCollection services, IConfiguration configuration)
    {
        var connectionString = ResolveConnectionString(configuration);

        services.AddSingleton<IDateTimeProvider, SystemDateTimeProvider>();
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

        return PlaceholderPattern().Replace(raw, match =>
        {
            var name = match.Groups[1].Value;
            var value = Environment.GetEnvironmentVariable(name);
            return value ?? throw new InvalidOperationException(
                $"La variable de entorno '{name}' referenciada por la cadena de conexión no está definida.");
        });
    }

    [GeneratedRegex(@"\$\{([A-Z0-9_]+)\}")]
    private static partial Regex PlaceholderPattern();
}
