using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using VoleyApp.Domain;

namespace VoleyApp.Infrastructure.Persistence.Configurations;

public sealed class EventConfiguration : IEntityTypeConfiguration<Event>
{
    public void Configure(EntityTypeBuilder<Event> builder)
    {
        builder.ToTable("events");
        builder.HasKey(e => e.Id);
        builder.Property(e => e.Id).ValueGeneratedNever();
        builder.Property(e => e.Title).HasMaxLength(200).IsRequired();
        builder.Property(e => e.Location).HasMaxLength(200);
        builder.Property(e => e.Type).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(e => e.RecurrenceType).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(e => e.RecurrenceDays).HasMaxLength(30);
        builder.Property(e => e.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(e => e.Version).IsConcurrencyToken();
        builder.HasOne<Team>().WithMany().HasForeignKey(e => e.TeamId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(e => new { e.AcademyId, e.TeamId, e.StartsAt });
    }
}

public sealed class EventOccurrenceConfiguration : IEntityTypeConfiguration<EventOccurrence>
{
    public void Configure(EntityTypeBuilder<EventOccurrence> builder)
    {
        builder.ToTable("event_occurrences");
        builder.HasKey(o => o.Id);
        builder.Property(o => o.Id).ValueGeneratedNever();
        builder.Property(o => o.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(o => o.ChangeReason).HasMaxLength(300);
        builder.Property(o => o.Version).IsConcurrencyToken();
        builder.HasOne<Event>().WithMany().HasForeignKey(o => o.EventId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Team>().WithMany().HasForeignKey(o => o.TeamId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(o => new { o.EventId, o.OriginallyStartsAt }).IsUnique();
        builder.HasIndex(o => new { o.AcademyId, o.StartsAt });
    }
}

public sealed class AbsenceNoticeConfiguration : IEntityTypeConfiguration<AbsenceNotice>
{
    public void Configure(EntityTypeBuilder<AbsenceNotice> builder)
    {
        builder.ToTable("absence_notices");
        builder.HasKey(n => n.Id);
        builder.Property(n => n.Id).ValueGeneratedNever();
        builder.Property(n => n.Reason).HasMaxLength(300);
        builder.HasOne<EventOccurrence>().WithMany().HasForeignKey(n => n.OccurrenceId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(n => n.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(n => new { n.AcademyId, n.OccurrenceId });
    }
}

public sealed class SessionConfiguration : IEntityTypeConfiguration<Session>
{
    public void Configure(EntityTypeBuilder<Session> builder)
    {
        builder.ToTable("sessions");
        builder.HasKey(s => s.Id);
        builder.Property(s => s.Id).ValueGeneratedNever();
        builder.Property(s => s.SessionType).HasConversion<string>().HasMaxLength(30).IsRequired();
        builder.Property(s => s.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(s => s.Opponent).HasMaxLength(150);
        builder.Property(s => s.SetsJson).HasColumnType("jsonb");
        builder.Property(s => s.Version).IsConcurrencyToken();
        builder.HasOne<Team>().WithMany().HasForeignKey(s => s.TeamId).OnDelete(DeleteBehavior.Restrict);
        builder.HasOne<EventOccurrence>().WithMany().HasForeignKey(s => s.OccurrenceId).OnDelete(DeleteBehavior.SetNull);
        builder.HasIndex(s => s.OccurrenceId).IsUnique().HasFilter("\"occurrence_id\" IS NOT NULL");
        builder.HasIndex(s => new { s.AcademyId, s.TeamId, s.StartedAt });
    }
}

public sealed class SessionPlayerConfiguration : IEntityTypeConfiguration<SessionPlayer>
{
    public void Configure(EntityTypeBuilder<SessionPlayer> builder)
    {
        builder.ToTable("session_players");
        builder.HasKey(p => new { p.SessionId, p.PlayerId });
        builder.Property(p => p.Version).IsConcurrencyToken();
        builder.HasOne<Session>().WithMany().HasForeignKey(p => p.SessionId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(p => p.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(p => new { p.AcademyId, p.PlayerId });
    }
}

public sealed class AttendanceConfiguration : IEntityTypeConfiguration<Attendance>
{
    public void Configure(EntityTypeBuilder<Attendance> builder)
    {
        builder.ToTable("attendance");
        builder.HasKey(a => a.Id);
        builder.Property(a => a.Id).ValueGeneratedNever();
        builder.Property(a => a.Status).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(a => a.Source).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(a => a.Note).HasMaxLength(500);
        builder.Property(a => a.Version).IsConcurrencyToken();
        builder.HasOne<Session>().WithMany().HasForeignKey(a => a.SessionId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(a => a.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(a => new { a.SessionId, a.PlayerId }).IsUnique();
        builder.HasIndex(a => new { a.AcademyId, a.PlayerId });
    }
}

public sealed class ChallengeDefinitionConfiguration : IEntityTypeConfiguration<ChallengeDefinition>
{
    public void Configure(EntityTypeBuilder<ChallengeDefinition> builder)
    {
        builder.ToTable("challenge_definitions");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).ValueGeneratedNever();
        builder.Property(c => c.Name).HasMaxLength(150).IsRequired();
        builder.Property(c => c.Description).HasMaxLength(500);
        builder.Property(c => c.Fundamental).HasConversion<string>().HasMaxLength(20);
        builder.Property(c => c.Protocol).IsRequired();
        builder.Property(c => c.Unit).HasMaxLength(30);
        builder.HasIndex(c => c.AcademyId);
    }
}

public sealed class ActionEntryConfiguration : IEntityTypeConfiguration<ActionEntry>
{
    public void Configure(EntityTypeBuilder<ActionEntry> builder)
    {
        builder.ToTable("action_entries");
        builder.HasKey(a => a.Id);
        builder.Property(a => a.Id).ValueGeneratedNever();
        builder.Property(a => a.Fundamental).HasConversion<string>().HasMaxLength(20).IsRequired();
        builder.Property(a => a.Zone).HasMaxLength(30);
        builder.Property(a => a.VoidReason).HasMaxLength(300);
        builder.HasOne<Session>().WithMany().HasForeignKey(a => a.SessionId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(a => a.PlayerId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(a => new { a.AcademyId, a.SessionId });
        builder.HasIndex(a => new { a.AcademyId, a.PlayerId });
        builder.HasIndex(a => a.ClientMutationId).IsUnique().HasFilter("\"client_mutation_id\" IS NOT NULL");
    }
}

public sealed class EffortEntryConfiguration : IEntityTypeConfiguration<EffortEntry>
{
    public void Configure(EntityTypeBuilder<EffortEntry> builder)
    {
        builder.ToTable("effort_entries");
        builder.HasKey(e => new { e.SessionId, e.PlayerId });
        builder.Property(e => e.Version).IsConcurrencyToken();
        builder.ToTable(t => t.HasCheckConstraint("ck_effort_entries_effort", "effort BETWEEN 1 AND 10"));
        builder.HasOne<Session>().WithMany().HasForeignKey(e => e.SessionId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Player>().WithMany().HasForeignKey(e => e.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasIndex(e => new { e.AcademyId, e.PlayerId });
    }
}

public sealed class PhysicalTestDefinitionConfiguration : IEntityTypeConfiguration<PhysicalTestDefinition>
{
    public void Configure(EntityTypeBuilder<PhysicalTestDefinition> builder)
    {
        builder.ToTable("physical_test_definitions");
        builder.HasKey(d => d.Id);
        builder.Property(d => d.Id).ValueGeneratedNever();
        builder.Property(d => d.Name).HasMaxLength(150).IsRequired();
        builder.Property(d => d.Protocol).IsRequired();
        builder.Property(d => d.Unit).HasMaxLength(30).IsRequired();
        builder.HasIndex(d => d.AcademyId);
    }
}

public sealed class PhysicalTestResultConfiguration : IEntityTypeConfiguration<PhysicalTestResult>
{
    public void Configure(EntityTypeBuilder<PhysicalTestResult> builder)
    {
        builder.ToTable("physical_test_results");
        builder.HasKey(r => r.Id);
        builder.Property(r => r.Id).ValueGeneratedNever();
        builder.Property(r => r.Value).HasColumnType("numeric(10,2)");
        builder.Property(r => r.TestedOn).HasColumnType("date");
        builder.Property(r => r.Notes).HasMaxLength(500);
        builder.Property(r => r.Version).IsConcurrencyToken();
        builder.HasOne<Player>().WithMany().HasForeignKey(r => r.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<PhysicalTestDefinition>().WithMany().HasForeignKey(r => r.DefinitionId).OnDelete(DeleteBehavior.Restrict);
        builder.HasIndex(r => new { r.PlayerId, r.DefinitionId, r.TestedOn }).IsUnique();
        builder.HasIndex(r => new { r.AcademyId, r.PlayerId });
    }
}

public sealed class CoachCommentConfiguration : IEntityTypeConfiguration<CoachComment>
{
    public void Configure(EntityTypeBuilder<CoachComment> builder)
    {
        builder.ToTable("coach_comments");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).ValueGeneratedNever();
        builder.Property(c => c.Body).HasMaxLength(2000).IsRequired();
        builder.Property(c => c.Version).IsConcurrencyToken();
        builder.HasOne<Player>().WithMany().HasForeignKey(c => c.PlayerId).OnDelete(DeleteBehavior.Cascade);
        builder.HasOne<Session>().WithMany().HasForeignKey(c => c.SessionId).OnDelete(DeleteBehavior.SetNull);
        builder.HasIndex(c => new { c.AcademyId, c.PlayerId });
    }
}

public sealed class ProcessedMutationConfiguration : IEntityTypeConfiguration<ProcessedMutation>
{
    public void Configure(EntityTypeBuilder<ProcessedMutation> builder)
    {
        builder.ToTable("processed_mutations");
        builder.HasKey(m => m.MutationId);
        builder.Property(m => m.MutationId).ValueGeneratedNever();
        builder.Property(m => m.DeviceId).HasMaxLength(128).IsRequired();
        builder.Property(m => m.EntityType).HasMaxLength(40).IsRequired();
        builder.Property(m => m.ResultJson).HasColumnType("jsonb").IsRequired();
        builder.HasIndex(m => new { m.AcademyId, m.ProcessedAt });
    }
}

public sealed class SyncConflictConfiguration : IEntityTypeConfiguration<SyncConflict>
{
    public void Configure(EntityTypeBuilder<SyncConflict> builder)
    {
        builder.ToTable("sync_conflicts");
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Id).ValueGeneratedNever();
        builder.Property(c => c.EntityType).HasMaxLength(40).IsRequired();
        builder.Property(c => c.DeviceId).HasMaxLength(128).IsRequired();
        builder.Property(c => c.ClientPayloadJson).HasColumnType("jsonb").IsRequired();
        builder.Property(c => c.ServerPayloadJson).HasColumnType("jsonb").IsRequired();
        builder.Property(c => c.ResolvedPayloadJson).HasColumnType("jsonb");
        builder.Property(c => c.Resolution).HasMaxLength(20);
        builder.HasIndex(c => new { c.AcademyId, c.ResolvedAt });
    }
}
