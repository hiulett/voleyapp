using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace VoleyApp.Infrastructure.Persistence;

/// <summary>Fábrica de diseño para <c>dotnet ef migrations</c> (no necesita conexión abierta).</summary>
public sealed class VoleyDbContextFactory : IDesignTimeDbContextFactory<VoleyDbContext>
{
    public VoleyDbContext CreateDbContext(string[] args)
    {
        var connectionString =
            Environment.GetEnvironmentVariable("VOLEY_DB_CONNECTION")
            ?? "Host=localhost;Port=5432;Database=voleyapp;Username=voley_admin;Password=postgres";

        var options = new DbContextOptionsBuilder<VoleyDbContext>()
            .UseNpgsql(connectionString)
            .UseSnakeCaseNamingConvention()
            .Options;

        return new VoleyDbContext(options);
    }
}
