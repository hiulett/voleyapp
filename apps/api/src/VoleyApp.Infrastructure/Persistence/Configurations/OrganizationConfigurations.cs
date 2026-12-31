using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class CategoryConfiguration : IEntityTypeConfiguration<Category>
{
    public void Configure(EntityTypeBuilder<Category> builder)
    {
        builder.ToTable("categories");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).ValueGeneratedNever();
        builder.Property(c => c.Name).HasMaxLength(100).IsRequired();
        builder.HasIndex(c => new { c.AcademyId, c.Name }).IsUnique();
    }
}

public sealed class TeamConfiguration : IEntityTypeConfiguration<Team>
{
    public void Configure(EntityTypeBuilder<Team> builder)
    {
        builder.ToTable("teams");
        builder.HasKey(t => t.Id);
        builder.Property(t => t.Id).ValueGeneratedNever();
        builder.Property(t => t.Name).HasMaxLength(120).IsRequired();
        builder.Property(t => t.SeasonLabel).HasMaxLength(60).IsRequired();
        builder.HasOne<Category>().WithMany().HasForeignKey(t => t.CategoryId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(t => t.AcademyId);
    }
}

public sealed class TeamStaffConfiguration : IEntityTypeConfiguration<TeamStaff>
{
    public void Configure(EntityTypeBuilder<TeamStaff> builder)
    {
        builder.ToTable("team_staff");
        builder.HasKey(s => s.Id);
        builder.Property(s => s.Id).ValueGeneratedNever();
        builder.Property(s => s.StaffRole).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.HasOne<Team>().WithMany().HasForeignKey(s => s.TeamId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<AcademyMembership>().WithMany().HasForeignKey(s => s.MembershipId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(s => new { s.AcademyId, s.TeamId });
        builder.HasIndex(s => s.MembershipId);
    }
}

public sealed class TeamPlayerConfiguration : IEntityTypeConfiguration<TeamPlayer>
{
    public void Configure(EntityTypeBuilder<TeamPlayer> builder)
    {
        builder.ToTable("team_players");
        builder.HasKey(tp => tp.Id);
        builder.Property(tp => tp.Id).ValueGeneratedNever();
        builder.HasOne<Team>().WithMany().HasForeignKey(tp => tp.TeamId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Player>().WithMany().HasForeignKey(tp => tp.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(tp => new { tp.AcademyId, tp.TeamId });

        // Una jugadora solo puede tener un equipo activo por academia (el historial queda en filas cerradas).
        builder.HasIndex(tp => tp.PlayerId)
            .IsUnique()
            .HasFilter("\"left_on\" IS NULL")
            .HasDatabaseName("ux_team_players_active_player");
    }
}

public sealed class PlayerConfiguration : IEntityTypeConfiguration<Player>
{
    public void Configure(EntityTypeBuilder<Player> builder)
    {
        builder.ToTable("players");
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Id).ValueGeneratedNever();
        builder.Property(p => p.FullName).HasMaxLength(200).IsRequired();
        builder.Property(p => p.BirthDate).HasColumnType("date").IsRequired();
        builder.Property(p => p.Position).HasMaxLength(40);
        builder.Property(p => p.UniformSize).HasMaxLength(20);
        builder.Property(p => p.EmergencyContactName).HasMaxLength(150);
        builder.Property(p => p.EmergencyContactPhone).HasMaxLength(40);
        builder.Property(p => p.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(p => p.JoinedOn).HasColumnType("date").IsRequired();
        builder.Property(p => p.WithdrawnOn).HasColumnType("date");
        builder.Property(p => p.Version).IsConcurrencyToken();
        builder.HasOne<User>().WithMany().HasForeignKey(p => p.UserId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(p => p.UserId).IsUnique().HasFilter("\"user_id\" IS NOT NULL");
        builder.HasIndex(p => new { p.AcademyId, p.Status });
    }
}

public sealed class PlayerMedicalConfiguration : IEntityTypeConfiguration<PlayerMedical>
{
    public void Configure(EntityTypeBuilder<PlayerMedical> builder)
    {
        builder.ToTable("player_medical");
        builder.HasKey(m => m.PlayerId);
        builder.Property(m => m.PlayerId).ValueGeneratedNever();
        builder.HasOne<Player>().WithOne().HasForeignKey<PlayerMedical>(m => m.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.Property(m => m.Version).IsConcurrencyToken();
    }
}

public sealed class PlayerGuardianConfiguration : IEntityTypeConfiguration<PlayerGuardian>
{
    public void Configure(EntityTypeBuilder<PlayerGuardian> builder)
    {
        builder.ToTable("player_guardians");
        builder.HasKey(g => g.Id);
        builder.Property(g => g.Id).ValueGeneratedNever();
        builder.Property(g => g.Relationship).HasMaxLength(60).IsRequired();
        builder.HasOne<Player>().WithMany().HasForeignKey(g => g.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<AcademyMembership>().WithMany().HasForeignKey(g => g.GuardianMembershipId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(g => new { g.AcademyId, g.PlayerId });
        builder.HasIndex(g => g.GuardianMembershipId);
        builder.HasIndex(g => new { g.PlayerId, g.GuardianMembershipId })
            .IsUnique()
            .HasFilter("\"unlinked_at\" IS NULL")
            .HasDatabaseName("ux_player_guardians_active_link");
    }
}

public sealed class ConsentConfiguration : IEntityTypeConfiguration<Consent>
{
    public void Configure(EntityTypeBuilder<Consent> builder)
    {
        builder.ToTable("consents");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).ValueGeneratedNever();
        builder.Property(c => c.ConsentType).HasConversion<string>().HasMaxLength(30).IsRequired();
        builder.Property(c => c.PolicyVersion).HasMaxLength(40).IsRequired();
        builder.Property(c => c.TextHash).HasMaxLength(128).IsRequired();
        builder.Property(c => c.EvidenceJson).HasColumnType("jsonb");
        builder.HasOne<Player>().WithMany().HasForeignKey(c => c.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(c => new { c.AcademyId, c.PlayerId });
        builder.HasIndex(c => new { c.PlayerId, c.ConsentType })
            .IsUnique()
            .HasFilter("\"revoked_at\" IS NULL")
            .HasDatabaseName("ux_consents_active_per_type");
    }
}
