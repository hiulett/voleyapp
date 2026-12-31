using Microsoft.EntityFrameworkCore;
using Serilog;
using VoleyApp.Infrastructure;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Worker;

// Modo migrador de un solo uso:  dotnet VoleyApp.Worker.dll migrate
// Aplica las migraciones de EF Core con la cadena ConnectionStrings__Default y termina.
// En producción se ejecuta dentro del contenedor con el usuario migrador (voley_admin).
var isMigrate = args.Length > 0 && string.Equals(args[0], "migrate", StringComparison.OrdinalIgnoreCase);

var builder = Host.CreateApplicationBuilder(isMigrate ? args[1..] : args);

builder.Services.AddSerilog((_, configuration) => configuration
    .MinimumLevel.Information()
    .Enrich.FromLogContext()
    .WriteTo.Console());

builder.Services.AddInfrastructure(builder.Configuration);

if (isMigrate)
{
    using var host = builder.Build();
    using var scope = host.Services.CreateScope();
    var logger = scope.ServiceProvider.GetRequiredService<ILoggerFactory>().CreateLogger("VoleyApp.Migrate");
    try
    {
        var db = scope.ServiceProvider.GetRequiredService<VoleyDbContext>();
        await db.Database.MigrateAsync();
        logger.LogInformation("Migraciones aplicadas correctamente.");
        return 0;
    }
    catch (Exception ex)
    {
        logger.LogError(ex, "Error aplicando migraciones.");
        return 1;
    }
}

builder.Services.AddHostedService<WorkerHeartbeatService>();

var app = builder.Build();
await app.RunAsync();
return 0;
