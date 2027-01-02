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

    // Fase 2: cancha
    public DbSet<Event> Events => Set<Event>();
    public DbSet<EventOccurrence> EventOccurrences => Set<EventOccurrence>();
    public DbSet<AbsenceNotice> AbsenceNotices => Set<AbsenceNotice>();
    public DbSet<Session> Sessions => Set<Session>();
    public DbSet<Match> Matches => Set<Match>();
    public DbSet<SessionPlayer> SessionPlayers => Set<SessionPlayer>();
    public DbSet<Attendance> Attendance => Set<Attendance>();
    public DbSet<ChallengeDefinition> ChallengeDefinitions => Set<ChallengeDefinition>();
    public DbSet<ActionEntry> ActionEntries => Set<ActionEntry>();
    public DbSet<EffortEntry> EffortEntries => Set<EffortEntry>();
    public DbSet<PhysicalTestDefinition> PhysicalTestDefinitions => Set<PhysicalTestDefinition>();
    public DbSet<PhysicalTestResult> PhysicalTestResults => Set<PhysicalTestResult>();
    public DbSet<CoachComment> CoachComments => Set<CoachComment>();
    public DbSet<ProcessedMutation> ProcessedMutations => Set<ProcessedMutation>();
    public DbSet<SyncConflict> SyncConflicts => Set<SyncConflict>();

    // Fase 3: progreso
    public DbSet<PlayerGoal> PlayerGoals => Set<PlayerGoal>();
    public DbSet<BadgeDefinition> BadgeDefinitions => Set<BadgeDefinition>();
    public DbSet<PlayerBadge> PlayerBadges => Set<PlayerBadge>();
    public DbSet<PlayerOfWeek> PlayersOfWeek => Set<PlayerOfWeek>();
    public DbSet<AttitudeEntry> AttitudeEntries => Set<AttitudeEntry>();
    public DbSet<Notification> Notifications => Set<Notification>();

    // Fase 4: cuotas y libro mayor
    public DbSet<Fee> Fees => Set<Fee>();
    public DbSet<FeeParticipant> FeeParticipants => Set<FeeParticipant>();
    public DbSet<FeeRuleAcceptance> FeeRuleAcceptances => Set<FeeRuleAcceptance>();
    public DbSet<FeeCharge> FeeCharges => Set<FeeCharge>();
    public DbSet<Payment> Payments => Set<Payment>();
    public DbSet<PaymentReversal> PaymentReversals => Set<PaymentReversal>();
    public DbSet<LedgerEntry> LedgerEntries => Set<LedgerEntry>();
    public DbSet<FeeDelivery> FeeDeliveries => Set<FeeDelivery>();
    public DbSet<FeeLotteryDraw> FeeLotteryDraws => Set<FeeLotteryDraw>();
    public DbSet<FeeWithdrawal> FeeWithdrawals => Set<FeeWithdrawal>();
    public DbSet<FeeEvent> FeeEvents => Set<FeeEvent>();

    // Fase 5: planificador de entrenamientos e inventario
    public DbSet<Drill> Drills => Set<Drill>();
    public DbSet<TrainingPlan> TrainingPlans => Set<TrainingPlan>();
    public DbSet<TrainingPlanItem> TrainingPlanItems => Set<TrainingPlanItem>();
    public DbSet<SessionPlanItem> SessionPlanItems => Set<SessionPlanItem>();
    public DbSet<SessionPlanItemPlayer> SessionPlanItemPlayers => Set<SessionPlanItemPlayer>();
    public DbSet<InventoryItem> InventoryItems => Set<InventoryItem>();
    public DbSet<InventoryMovement> InventoryMovements => Set<InventoryMovement>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.ApplyConfigurationsFromAssembly(typeof(VoleyDbContext).Assembly);

        // server_seq: lo asigna un trigger/sequence de PostgreSQL (sync_seq) en cada INSERT/UPDATE.
        foreach (var entityType in modelBuilder.Model.GetEntityTypes())
        {
            if (entityType.ClrType.GetProperty("ServerSeq") is { PropertyType: var propertyType }
                && propertyType == typeof(long))
            {
                modelBuilder.Entity(entityType.ClrType)
                    .Property("ServerSeq")
                    .HasColumnName("server_seq")
                    .ValueGeneratedOnAdd();
            }
        }
    }
}
