using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class InventoryItemConfiguration : IEntityTypeConfiguration<InventoryItem>
{
    public void Configure(EntityTypeBuilder<InventoryItem> builder)
    {
        builder.ToTable("inventory_items", t =>
        {
            t.HasCheckConstraint("ck_inventory_items_quantities", "quantity_total >= 0 AND quantity_available >= 0 AND quantity_available <= quantity_total");
        });
        builder.HasKey(i => i.Id);
        builder.Property(i => i.Id).ValueGeneratedNever();
        builder.Property(i => i.Name).HasMaxLength(150).IsRequired();
        builder.Property(i => i.Kind).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(i => i.Size).HasMaxLength(40);
        builder.Property(i => i.UnitCost).HasColumnType("numeric(12,2)");
        builder.Property(i => i.Notes).HasMaxLength(500);
        builder.Property(i => i.Version).IsConcurrencyToken();
        builder.HasOne<Team>().WithMany().HasForeignKey(i => i.TeamId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(i => new { i.TeamId, i.IsActive });
    }
}

public sealed class InventoryMovementConfiguration : IEntityTypeConfiguration<InventoryMovement>
{
    public void Configure(EntityTypeBuilder<InventoryMovement> builder)
    {
        builder.ToTable("inventory_movements");
        builder.HasKey(m => m.Id);
        builder.Property(m => m.Id).ValueGeneratedNever();
        builder.Property(m => m.Type).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(m => m.Note).HasMaxLength(500);
        builder.HasOne<InventoryItem>().WithMany().HasForeignKey(m => m.ItemId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(m => m.PlayerId).OnDelete(DeleteBehavior.SetNull);
        builder.HasOne<Fee>().WithMany().HasForeignKey(m => m.FeeId).OnDelete(DeleteBehavior.SetNull);
        builder.HasIndex(m => new { m.ItemId, m.CreatedAt });
    }
}
