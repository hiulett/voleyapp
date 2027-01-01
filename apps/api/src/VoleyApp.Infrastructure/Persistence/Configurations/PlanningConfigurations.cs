using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class DrillConfiguration : IEntityTypeConfiguration<Drill>
{
    public void Configure(EntityTypeBuilder<Drill> builder)
    {
        builder.ToTable("drills");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).ValueGeneratedNever();
        builder.Property(d => d.Name).HasMaxLength(150).IsRequired();
        builder.Property(d => d.Description).HasMaxLength(1000);
        builder.Property(d => d.Category).HasMaxLength(40).IsRequired();
        builder.Property(d => d.Focus).HasMaxLength(80);
        builder.Property(d => d.Version).IsConcurrencyToken();
        builder.HasIndex(d => new { d.AcademyId, d.IsActive });
    }
}

public sealed class SessionPlanItemConfiguration : IEntityTypeConfiguration<SessionPlanItem>
{
    public void Configure(EntityTypeBuilder<SessionPlanItem> builder)
    {
        builder.ToTable("session_plan_items");
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).ValueGeneratedNever();
        builder.Property(i => i.Name).HasMaxLength(150).IsRequired();
        builder.Property(i => i.Description).HasMaxLength(1000);
        builder.HasOne<Session>().WithMany().HasForeignKey(i => i.SessionId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Drill>().WithMany().HasForeignKey(i => i.DrillId).OnDelete(DeleteBehavior.SetNull);
        builder.HasIndex(i => new { i.SessionId, i.SortOrder });
    }
}
