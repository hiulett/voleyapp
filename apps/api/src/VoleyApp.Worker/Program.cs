using Microsoft.EntityFrameworkCore;
using Serilog;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure;
using VoleyApp.Infrastructure.Persistence;
using VoleyApp.Worker;

// Comandos de un solo uso (terminan y devuelven código de salida):
//   dotnet VoleyApp.Worker.dll migrate                  -> aplica migraciones EF Core
//   dotnet VoleyApp.Worker.dll create-platform-admin    -> crea/promueve administrador de plataforma
//                                                          (env: VOLEY_ADMIN_EMAIL, VOLEY_ADMIN_PASSWORD, VOLEY_ADMIN_NAME)
// Sin argumentos: inicia el Worker como servicio en segundo plano.
var command = args.Length > 0 ? args[0].ToLowerInvariant() : string.Empty;
var isOneShot = command is "migrate" or "create-platform-admin";

var builder = Host.CreateApplicationBuilder(isOneShot ? args.Skip(1).ToArray() : args);

builder.Services.AddSerilog((_, configuration) => configuration
    .MinimumLevel.Information()
    .Enrich.FromLogContext()
    .WriteTo.Console());

builder.Services.AddInfrastructure(builder.Configuration);

if (isOneShot)
{
    using var host = builder.Build();
    using var scope = host.Services.CreateScope();
    var logger = scope.ServiceProvider.GetRequiredService<ILoggerFactory>().CreateLogger("VoleyApp.Cli");
    var db = scope.ServiceProvider.GetRequiredService<VoleyDbContext>();
    var clock = scope.ServiceProvider.GetRequiredService<IDateTimeProvider>();

    try
    {
        if (command == "migrate")
        {
            await db.Database.MigrateAsync();
            logger.LogInformation("Migraciones aplicadas correctamente.");
            return 0;
        }

        var email = Environment.GetEnvironmentVariable("VOLEY_ADMIN_EMAIL");
        var password = Environment.GetEnvironmentVariable("VOLEY_ADMIN_PASSWORD");
        var name = Environment.GetEnvironmentVariable("VOLEY_ADMIN_NAME") ?? "Administrador de plataforma";
        if (string.IsNullOrWhiteSpace(email) || string.IsNullOrWhiteSpace(password) || password.Length < 12)
        {
            logger.LogError("Defina VOLEY_ADMIN_EMAIL y VOLEY_ADMIN_PASSWORD (mínimo 12 caracteres).");
            return 1;
        }

        var hasher = scope.ServiceProvider.GetRequiredService<IPasswordHasher>();
        var normalizedEmail = User.NormalizeEmail(email);
        var user = await db.Users.FirstOrDefaultAsync(u => u.Email == normalizedEmail);
        if (user is null)
        {
            user = User.Create(email, name, hasher.Hash(password), clock.UtcNow, isPlatformAdmin: true);
            db.Users.Add(user);
            logger.LogInformation("Administrador de plataforma creado: {Email}", user.Email);
        }
        else
        {
            user.SetPasswordHash(hasher.Hash(password), clock.UtcNow);
            if (!user.IsPlatformAdmin)
            {
                user.GrantPlatformAdmin(clock.UtcNow);
            }

            logger.LogInformation("Administrador de plataforma actualizado: {Email}", user.Email);
        }

        await db.SaveChangesAsync();
        logger.LogInformation("Listo. UserId={UserId}", user.Id);
        return 0;
    }
    catch (Exception ex)
    {
        logger.LogError(ex, "Error ejecutando el comando {Command}.", command);
        return 1;
    }
}

builder.Services.AddHostedService<WorkerHeartbeatService>();
builder.Services.AddHostedService<ProgressJobsService>();

var app = builder.Build();
await app.RunAsync();
return 0;
