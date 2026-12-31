using Microsoft.EntityFrameworkCore;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence;

public sealed class VoleyDbContext(DbContextOptions<VoleyDbContext> options) : DbContext(options)
{
    public DbSet<Academy> Academies => Set<Academy>();
    public DbSet<User> Users => Set<User>();
    public DbSet<AcademyMembership> Memberships => Set<AcademyMembership>();
    public DbSet<RefreshToken> RefreshTokens => Set<RefreshToken>();
    public DbSet<Invitation> Invitations => Set<Invitation>();
    public DbSet<Category> Categories => Set<Category>();
    public DbSet<Team> Teams => Set<Team>();
    public DbSet<TeamStaff> TeamStaff => Set<TeamStaff>();
    public DbSet<TeamPlayer> TeamPlayers => Set<TeamPlayer>();
    public DbSet<Player> Players => Set<Player>();
    public DbSet<PlayerMedical> PlayerMedical => Set<PlayerMedical>();
    public DbSet<PlayerGuardian> PlayerGuardians => Set<PlayerGuardian>();
    public DbSet<Consent> Consents => Set<Consent>();
    public DbSet<AuditLog> AuditLogs => Set<AuditLog>();
    public DbSet<SensitiveAccessLog> SensitiveAccessLogs => Set<SensitiveAccessLog>();
    public DbSet<DataSubjectRequest> DataSubjectRequests => Set<DataSubjectRequest>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(VoleyDbContext).Assembly);
    }
}
