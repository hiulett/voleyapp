using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class FeeConfiguration : IEntityTypeConfiguration<Fee>
{
    public void Configure(EntityTypeBuilder<Fee> builder)
    {
        builder.ToTable("fees", t =>
        {
            t.HasCheckConstraint("ck_fees_amount_positive", "amount > 0");
            t.HasCheckConstraint("ck_fees_purpose_required", "length(btrim(purpose)) > 0");
        });
        builder.HasKey(f => f.Id);
        builder.Property(f => f.Id).ValueGeneratedNever();
        builder.Property(f => f.Name).HasMaxLength(150).IsRequired();
        builder.Property(f => f.Purpose).HasMaxLength(300).IsRequired();
        builder.Property(f => f.Amount).HasColumnType("numeric(12,2)");
        builder.Property(f => f.Frequency).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(f => f.StartsOn).HasColumnType("date");
        builder.Property(f => f.EndsOn).HasColumnType("date");
        builder.Property(f => f.GoalAmount).HasColumnType("numeric(12,2)");
        builder.Property(f => f.GoalDescription).HasMaxLength(300);
        builder.Property(f => f.RulesText).IsRequired();
        builder.Property(f => f.DeliveryMethod).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(f => f.BallPrice).HasColumnType("numeric(12,2)");
        builder.Property(f => f.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(f => f.Version).IsConcurrencyToken();
        builder.HasOne<Team>().WithMany().HasForeignKey(f => f.TeamId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(f => new { f.AcademyId, f.Status });
    }
}

public sealed class FeeParticipantConfiguration : IEntityTypeConfiguration<FeeParticipant>
{
    public void Configure(EntityTypeBuilder<FeeParticipant> builder)
    {
        builder.ToTable("fee_participants");
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Id).ValueGeneratedNever();
        builder.Property(p => p.JoinedOn).HasColumnType("date");
        builder.Property(p => p.WithdrawnOn).HasColumnType("date");
        builder.Property(p => p.Status).HasConversion<string>().HasMaxLength(30).IsRequired();
        builder.Property(p => p.StartMode).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(p => p.Version).IsConcurrencyToken();
        builder.HasOne<Fee>().WithMany().HasForeignKey(p => p.FeeId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(p => p.PlayerId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(p => new { p.FeeId, p.PlayerId }).IsUnique();
        builder.HasIndex(p => new { p.AcademyId, p.PlayerId });
    }
}

public sealed class FeeRuleAcceptanceConfiguration : IEntityTypeConfiguration<FeeRuleAcceptance>
{
    public void Configure(EntityTypeBuilder<FeeRuleAcceptance> builder)
    {
        builder.ToTable("fee_rule_acceptances");
        builder.HasKey(a => a.Id);
        builder.Property(a => a.Id).ValueGeneratedNever();
        builder.Property(a => a.RulesTextHash).HasMaxLength(128).IsRequired();
        builder.Property(a => a.EvidenceJson).HasColumnType("jsonb");
        builder.HasOne<FeeParticipant>().WithMany().HasForeignKey(a => a.FeeParticipantId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(a => new { a.AcademyId, a.FeeParticipantId });
    }
}

public sealed class FeeChargeConfiguration : IEntityTypeConfiguration<FeeCharge>
{
    public void Configure(EntityTypeBuilder<FeeCharge> builder)
    {
        builder.ToTable("fee_charges");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).ValueGeneratedNever();
        builder.Property(c => c.PeriodKey).HasMaxLength(60).IsRequired();
        builder.Property(c => c.PeriodStart).HasColumnType("date");
        builder.Property(c => c.DueDate).HasColumnType("date");
        builder.Property(c => c.Amount).HasColumnType("numeric(12,2)");
        builder.HasOne<Fee>().WithMany().HasForeignKey(c => c.FeeId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(c => c.PlayerId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(c => new { c.FeeId, c.PlayerId, c.PeriodKey }).IsUnique();
        builder.HasIndex(c => new { c.AcademyId, c.PlayerId });
    }
}

public sealed class PaymentConfiguration : IEntityTypeConfiguration<Payment>
{
    public void Configure(EntityTypeBuilder<Payment> builder)
    {
        builder.ToTable("payments", t => t.HasCheckConstraint("ck_payments_amount_positive", "amount > 0"));
        builder.HasKey(p => p.Id);
        builder.Property(p => p.Id).ValueGeneratedNever();
        builder.Property(p => p.Amount).HasColumnType("numeric(12,2)");
        builder.Property(p => p.PaidOn).HasColumnType("date");
        builder.Property(p => p.Method).HasMaxLength(20).IsRequired();
        builder.Property(p => p.Reference).HasMaxLength(120);
        builder.Property(p => p.Notes).HasMaxLength(500);
        builder.HasOne<Fee>().WithMany().HasForeignKey(p => p.FeeId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<Player>().WithMany().HasForeignKey(p => p.PlayerId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(p => new { p.AcademyId, p.FeeId, p.PlayerId });
    }
}

public sealed class PaymentReversalConfiguration : IEntityTypeConfiguration<PaymentReversal>
{
    public void Configure(EntityTypeBuilder<PaymentReversal> builder)
    {
        builder.ToTable("payment_reversals");
        builder.HasKey(r => r.Id);
        builder.Property(r => r.Id).ValueGeneratedNever();
        builder.Property(r => r.Reason).HasMaxLength(300).IsRequired();
        builder.HasOne<Payment>().WithMany().HasForeignKey(r => r.PaymentId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(r => r.PaymentId).IsUnique();
        builder.HasIndex(r => r.AcademyId);
    }
}

public sealed class LedgerEntryConfiguration : IEntityTypeConfiguration<LedgerEntry>
{
    public void Configure(EntityTypeBuilder<LedgerEntry> builder)
    {
        builder.ToTable("ledger_entries");
        builder.HasKey(l => l.Id);
        builder.Property(l => l.Id).UseIdentityByDefaultColumn();
        builder.Property(l => l.EntryType).HasConversion<string>().HasMaxLength(30).IsRequired();
        builder.Property(l => l.Amount).HasColumnType("numeric(12,2)");
        builder.Property(l => l.PotAmount).HasColumnType("numeric(12,2)");
        builder.Property(l => l.OccurredOn).HasColumnType("date");
        builder.Property(l => l.Memo).HasMaxLength(300);
        builder.HasOne<Fee>().WithMany().HasForeignKey(l => l.FeeId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(l => new { l.AcademyId, l.FeeId, l.PlayerId });
        builder.HasIndex(l => l.FeeId);
    }
}

public sealed class FeeDeliveryConfiguration : IEntityTypeConfiguration<FeeDelivery>
{
    public void Configure(EntityTypeBuilder<FeeDelivery> builder)
    {
        builder.ToTable("fee_deliveries");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).ValueGeneratedNever();
        builder.Property(d => d.UnitCost).HasColumnType("numeric(12,2)");
        builder.Property(d => d.DeliveredOn).HasColumnType("date");
        builder.Property(d => d.Notes).HasMaxLength(300);
        builder.Property(d => d.Version).IsConcurrencyToken();
        builder.HasOne<Fee>().WithMany().HasForeignKey(d => d.FeeId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(d => d.PlayerId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(d => new { d.FeeId, d.PlayerId, d.RoundNo }).IsUnique();
        builder.HasIndex(d => new { d.AcademyId, d.FeeId });
    }
}

public sealed class FeeLotteryDrawConfiguration : IEntityTypeConfiguration<FeeLotteryDraw>
{
    public void Configure(EntityTypeBuilder<FeeLotteryDraw> builder)
    {
        builder.ToTable("fee_lottery_draws");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).ValueGeneratedNever();
        builder.Property(d => d.Seed).HasMaxLength(128).IsRequired();
        builder.Property(d => d.Algorithm).HasMaxLength(60).IsRequired();
        builder.Property(d => d.ResultJson).HasColumnType("jsonb").IsRequired();
        builder.HasOne<Fee>().WithMany().HasForeignKey(d => d.FeeId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(d => new { d.FeeId, d.RoundNo }).IsUnique();
    }
}

public sealed class FeeWithdrawalConfiguration : IEntityTypeConfiguration<FeeWithdrawal>
{
    public void Configure(EntityTypeBuilder<FeeWithdrawal> builder)
    {
        builder.ToTable("fee_withdrawals");
        builder.HasKey(w => w.Id);
        builder.Property(w => w.Id).ValueGeneratedNever();
        builder.Property(w => w.WithdrawnOn).HasColumnType("date");
        builder.Property(w => w.Decision).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(w => w.Amount).HasColumnType("numeric(12,2)");
        builder.Property(w => w.DifferenceShown).HasColumnType("numeric(12,2)");
        builder.Property(w => w.Reason).HasMaxLength(400).IsRequired();
        builder.HasOne<Fee>().WithMany().HasForeignKey(w => w.FeeId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<FeeParticipant>().WithMany().HasForeignKey(w => w.FeeParticipantId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(w => new { w.AcademyId, w.FeeId });
    }
}

public sealed class FeeEventConfiguration : IEntityTypeConfiguration<FeeEvent>
{
    public void Configure(EntityTypeBuilder<FeeEvent> builder)
    {
        builder.ToTable("fee_events");
        builder.HasKey(e => e.Id);
        builder.Property(e => e.Id).ValueGeneratedNever();
        builder.Property(e => e.Type).HasMaxLength(60).IsRequired();
        builder.Property(e => e.PayloadJson).HasColumnType("jsonb").IsRequired();
        builder.HasOne<Fee>().WithMany().HasForeignKey(e => e.FeeId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(e => new { e.AcademyId, e.FeeId });
    }
}
