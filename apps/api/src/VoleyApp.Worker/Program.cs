using Serilog;
using VoleyApp.Infrastructure;
using VoleyApp.Worker;

var builder = Host.CreateApplicationBuilder(args);

builder.Services.AddSerilog((_, configuration) => configuration
    .MinimumLevel.Information()
    .Enrich.FromLogContext()
    .WriteTo.Console());

builder.Services.AddInfrastructure(builder.Configuration);
builder.Services.AddHostedService<WorkerHeartbeatService>();

var host = builder.Build();
host.Run();
