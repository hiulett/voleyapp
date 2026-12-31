using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class PlayerGoalConfiguration : IEntityTypeConfiguration<PlayerGoal>
{
    public void Configure(EntityTypeBuilder<PlayerGoal> builder)
    {
        builder.ToTable("player_goals");
        builder.HasKey(g => g.Id);
        builder.Property(g => g.Id).ValueGeneratedNever();
        builder.Property(g => g.MetricCode).HasMaxLength(40).IsRequired();
        builder.Property(g => g.BaselineValue).HasColumnType("numeric(12,4)");
        builder.Property(g => g.TargetValue).HasColumnType("numeric(12,4)");
        builder.Property(g => g.Direction).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(g => g.StartDate).HasColumnType("date");
        builder.Property(g => g.DueDate).HasColumnType("date");
        builder.Property(g => g.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(g => g.Notes).HasMaxLength(500);
        builder.Property(g => g.Version).IsConcurrencyToken();
        builder.HasOne<Player>().WithMany().HasForeignKey(g => g.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<PhysicalTestDefinition>().WithMany().HasForeignKey(g => g.PhysicalTestDefinitionId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(g => new { g.AcademyId, g.PlayerId });
    }
}

public sealed class BadgeDefinitionConfiguration : IEntityTypeConfiguration<BadgeDefinition>
{
    public void Configure(EntityTypeBuilder<BadgeDefinition> builder)
    {
        builder.ToTable("badge_definitions");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).ValueGeneratedNever();
        builder.Property(d => d.Code).HasMaxLength(60).IsRequired();
        builder.Property(d => d.Name).HasMaxLength(120).IsRequired();
        builder.Property(d => d.Description).HasMaxLength(400).IsRequired();
        builder.Property(d => d.Icon).HasMaxLength(40).IsRequired();
        builder.Property(d => d.RuleType).HasConversion<string>().HasMaxLength(30).IsRequired();
        builder.Property(d => d.RuleJson).HasColumnType("jsonb").IsRequired();
        builder.HasIndex(d => new { d.AcademyId, d.Code }).IsUnique();
    }
}

public sealed class PlayerBadgeConfiguration : IEntityTypeConfiguration<PlayerBadge>
{
    public void Configure(EntityTypeBuilder<PlayerBadge> builder)
    {
        builder.ToTable("player_badges");
        builder.HasKey(b => b.Id);
        builder.Property(b => b.Id).ValueGeneratedNever();
        builder.Property(b => b.EvidenceJson).HasColumnType("jsonb");
        builder.Property(b => b.Reason).HasMaxLength(300).IsRequired();
        builder.HasOne<Player>().WithMany().HasForeignKey(b => b.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<BadgeDefinition>().WithMany().HasForeignKey(b => b.BadgeDefinitionId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(b => new { b.PlayerId, b.BadgeDefinitionId }).IsUnique();
        builder.HasIndex(b => new { b.AcademyId, b.PlayerId });
    }
}

public sealed class PlayerOfWeekConfiguration : IEntityTypeConfiguration<PlayerOfWeek>
{
    public void Configure(EntityTypeBuilder<PlayerOfWeek> builder)
    {
        builder.ToTable("player_of_week");
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Id).ValueGeneratedNever();
        builder.Property(p => p.Reason).IsRequired();
        builder.Property(p => p.SuggestionSnapshotJson).HasColumnType("jsonb");
        builder.Property(p => p.WeekStart).HasColumnType("date");
        builder.HasOne<Team>().WithMany().HasForeignKey(p => p.TeamId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(p => p.PlayerId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(p => new { p.TeamId, p.WeekStart }).IsUnique();
    }
}

public sealed class AttitudeEntryConfiguration : IEntityTypeConfiguration<AttitudeEntry>
{
    public void Configure(EntityTypeBuilder<AttitudeEntry> builder)
    {
        builder.ToTable("attitude_entries", t => t.HasCheckConstraint("ck_attitude_entries_score", "score BETWEEN 1 AND 5"));
        builder.HasKey(a => new { a.SessionId, a.PlayerId });
        builder.Property(a => a.Note).HasMaxLength(300);
        builder.Property(a => a.Version).IsConcurrencyToken();
        builder.HasOne<Session>().WithMany().HasForeignKey(a => a.SessionId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(a => a.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(a => new { a.AcademyId, a.PlayerId });
    }
}

public sealed class NotificationConfiguration : IEntityTypeConfiguration<Notification>
{
    public void Configure(EntityTypeBuilder<Notification> builder)
    {
        builder.ToTable("notifications");
        builder.HasKey(n => n.Id);
        builder.Property(n => n.Id).ValueGeneratedNever();
        builder.Property(n => n.Type).HasMaxLength(60).IsRequired();
        builder.Property(n => n.Title).HasMaxLength(200).IsRequired();
        builder.Property(n => n.Body).HasMaxLength(1000).IsRequired();
        builder.Property(n => n.DataJson).HasColumnType("jsonb");
        builder.Property(n => n.DedupeKey).HasMaxLength(160);
        builder.HasIndex(n => new { n.UserId, n.CreatedAt });
        builder.HasIndex(n => new { n.UserId, n.DedupeKey }).IsUnique().HasFilter("\"dedupe_key\" IS NOT NULL");
    }
}
