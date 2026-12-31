using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class AcademyConfiguration : IEntityTypeConfiguration<Academy>
{
    public void Configure(EntityTypeBuilder<Academy> builder)
    {
        builder.ToTable("academies", table =>
            table.HasCheckConstraint("ck_academies_status", "status IN ('Active', 'Suspended')"));

        builder.HasKey(a => a.Id);
        builder.Property(a => a.Id).HasColumnName("id").ValueGeneratedNever();
        builder.Property(a => a.Name).HasColumnName("name").HasMaxLength(200).IsRequired();
        builder.Property(a => a.Slug).HasColumnName("slug").HasMaxLength(100).IsRequired();
        builder.HasIndex(a => a.Slug).IsUnique();
        builder.Property(a => a.Status).HasColumnName("status").HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(a => a.Timezone).HasColumnName("timezone").HasMaxLength(64).IsRequired();
        builder.Property(a => a.SettingsJson).HasColumnName("settings").HasColumnType("jsonb").IsRequired();
        builder.Property(a => a.CreatedAt).HasColumnName("created_at").IsRequired();
        builder.Property(a => a.UpdatedAt).HasColumnName("updated_at").IsRequired();
        builder.Property(a => a.Version).HasColumnName("version").IsRequired().IsConcurrencyToken();
    }
}
