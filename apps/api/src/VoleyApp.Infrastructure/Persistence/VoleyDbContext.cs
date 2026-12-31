using Microsoft.EntityFrameworkCore;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence;

public sealed class VoleyDbContext(DbContextOptions<VoleyDbContext> options) : DbContext(options)
{
    public DbSet<Academy> Academies => Set<Academy>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(VoleyDbContext).Assembly);
    }
}
