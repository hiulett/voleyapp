using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class DrillConfiguration : IEntityTypeConfiguration<Drill>
{
    public void Configure(EntityTypeBuilder<Drill> builder)
    {
        builder.ToTable("drills", t =>
        {
            t.HasCheckConstraint("ck_drills_duration", "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");
        });
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).ValueGeneratedNever();
        builder.Property(d => d.Name).HasMaxLength(150).IsRequired();
        builder.Property(d => d.Description).HasMaxLength(1000);
        builder.Property(d => d.Category).HasMaxLength(40).IsRequired();
        builder.Property(d => d.Focus).HasMaxLength(80);
        builder.Property(d => d.Repetitions).HasMaxLength(80);
        builder.Property(d => d.Version).IsConcurrencyToken();
        builder.HasIndex(d => new { d.AcademyId, d.IsActive });
    }
}

public sealed class TrainingPlanConfiguration : IEntityTypeConfiguration<TrainingPlan>
{
    public void Configure(EntityTypeBuilder<TrainingPlan> builder)
    {
        builder.ToTable("training_plans");
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Id).ValueGeneratedNever();
        builder.Property(p => p.Name).HasMaxLength(150).IsRequired();
        builder.Property(p => p.Activity).HasConversion<string>().HasMaxLength(30).IsRequired();
        builder.Property(p => p.Description).HasMaxLength(1000);
        builder.Property(p => p.Version).IsConcurrencyToken();
        builder.HasOne<Team>().WithMany().HasForeignKey(p => p.TeamId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<ChallengeDefinition>().WithMany().HasForeignKey(p => p.ChallengeDefinitionId).OnDelete(DeleteBehavior.SetNull);
        builder.HasIndex(p => new { p.AcademyId, p.IsActive });
        builder.HasIndex(p => new { p.TeamId, p.Activity });
    }
}

public sealed class TrainingPlanItemConfiguration : IEntityTypeConfiguration<TrainingPlanItem>
{
    public void Configure(EntityTypeBuilder<TrainingPlanItem> builder)
    {
        builder.ToTable("training_plan_items", t =>
        {
            t.HasCheckConstraint("ck_training_plan_items_duration", "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");
        });
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).ValueGeneratedNever();
        builder.Property(i => i.Name).HasMaxLength(150).IsRequired();
        builder.Property(i => i.Description).HasMaxLength(1000);
        builder.HasOne<TrainingPlan>().WithMany().HasForeignKey(i => i.PlanId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Drill>().WithMany().HasForeignKey(i => i.DrillId).OnDelete(DeleteBehavior.SetNull);
        builder.HasIndex(i => new { i.PlanId, i.SortOrder });
    }
}

public sealed class SessionPlanItemConfiguration : IEntityTypeConfiguration<SessionPlanItem>
{
    public void Configure(EntityTypeBuilder<SessionPlanItem> builder)
    {
        builder.ToTable("session_plan_items", t =>
        {
            t.HasCheckConstraint("ck_session_plan_items_duration", "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");
        });
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).ValueGeneratedNever();
        builder.Property(i => i.Name).HasMaxLength(150).IsRequired();
        builder.Property(i => i.Description).HasMaxLength(1000);
        builder.Property(i => i.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.HasOne<Session>().WithMany().HasForeignKey(i => i.SessionId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Drill>().WithMany().HasForeignKey(i => i.DrillId).OnDelete(DeleteBehavior.SetNull);
        builder.HasIndex(i => new { i.SessionId, i.SortOrder });
    }
}
