using VoleyApp.Domain;

namespace VoleyApp.Domain.Tests;

public sealed class PlanningDomainTests
{
    private static readonly DateTimeOffset Now = new(2027, 1, 10, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Ejercicio_valida_nombre_duracion_descanso_series_y_jugadoras()
    {
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "  ", null, "Tecnica", null, 600, 30, 1, null, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "Saque", null, "Tecnica", null, 0, 30, 1, null, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "Saque", null, "Tecnica", null, 600, -1, 1, null, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "Saque", null, "Tecnica", null, 600, 30, 0, null, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "Saque", null, "Tecnica", null, 600, 30, 1, null, 0, Guid.NewGuid(), Now));

        var drill = Drill.Create(Guid.NewGuid(), " Saque en parejas ", null, null, "Saque", 720, 45, 3, "3x10 saques", 6, Guid.NewGuid(), Now);
        Assert.Equal("Saque en parejas", drill.Name);
        Assert.Equal("Tecnica", drill.Category);
        Assert.Equal(720, drill.DurationSeconds);
        Assert.Equal(45, drill.RestSeconds);
        Assert.Equal(3, drill.Sets);
        Assert.True(drill.IsActive);

        drill.Update("Saque en parejas v2", "Desc", "Tecnica", "Saque", 900, 30, 4, "4x8", 4, Now.AddMinutes(1));
        Assert.Equal(900, drill.DurationSeconds);
        Assert.Equal(4, drill.Sets);
        Assert.Equal(2, drill.Version);
        drill.Deactivate(Now.AddMinutes(2));
        Assert.False(drill.IsActive);
    }

    [Fact]
    public void Plan_exige_nombre_y_duracion_valida()
    {
        Assert.Throws<ArgumentException>(() => TrainingPlan.Create(Guid.NewGuid(), null, " ", PlanActivity.Training, null, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => TrainingPlan.Create(Guid.NewGuid(), null, "Plan", PlanActivity.Training, null, 0, Guid.NewGuid(), Now));

        var plan = TrainingPlan.Create(Guid.NewGuid(), null, "Práctica con reto", PlanActivity.Training, "10 saques", 20, Guid.NewGuid(), Now);
        Assert.Equal(PlanActivity.Training, plan.Activity);
        Assert.Equal(20, plan.TargetMinutes);

        plan.Update(null, "Práctica con reto v2", PlanActivity.MeasurableChallenge, null, 45, Now.AddMinutes(1));
        Assert.Equal(PlanActivity.MeasurableChallenge, plan.Activity);
        Assert.Equal(45, plan.TargetMinutes);
        Assert.Equal(2, plan.Version);
    }

    [Fact]
    public void Item_de_plan_y_ejecucion_con_temporizador()
    {
        Assert.Throws<ArgumentException>(() => TrainingPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), PlanItemKind.Exercise, null, null, "", null, 60, 30, 1, 0, Now));
        Assert.Throws<ArgumentException>(() => TrainingPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), PlanItemKind.Exercise, null, null, "Saque", null, 0, 30, 1, 0, Now));
        Assert.Throws<ArgumentException>(() => SessionPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), PlanItemKind.Exercise, null, null, "", null, 60, 30, 1, 0, Now));
        // Un bloque de reto exige la definición del reto.
        Assert.Throws<ArgumentException>(() => SessionPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), PlanItemKind.Challenge, null, null, "Reto", null, 0, 0, 1, 0, Now));

        var item = SessionPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), PlanItemKind.Exercise, null, null, " Calentamiento ", "5 minutos de trote", 480, 30, 2, 0, Now);
        Assert.Equal("Calentamiento", item.Name);
        Assert.Equal(480, item.DurationSeconds);
        Assert.Equal(30, item.RestSeconds);
        Assert.Equal(PlanItemStatus.Pending, item.Status);

        item.MarkRun(PlanItemStatus.Done, Now.AddMinutes(1), Now.AddMinutes(10), 540, Now.AddMinutes(10));
        Assert.Equal(PlanItemStatus.Done, item.Status);
        Assert.Equal(540, item.ElapsedSeconds);
        Assert.Equal(Now.AddMinutes(10), item.CompletedAt);

        item.MarkRun(PlanItemStatus.Skipped, null, Now.AddMinutes(11), -5, Now.AddMinutes(11));
        Assert.Equal(PlanItemStatus.Skipped, item.Status);
        Assert.Equal(0, item.ElapsedSeconds);

        var challengeId = Guid.NewGuid();
        var challenge = SessionPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), PlanItemKind.Challenge, null, challengeId, "Reto de saque", null, 0, 0, 1, 1, Now);
        Assert.Equal(PlanItemKind.Challenge, challenge.Kind);
        Assert.Equal(challengeId, challenge.ChallengeDefinitionId);
        Assert.Equal(0, challenge.DurationSeconds);
        var restriction = SessionPlanItemPlayer.Create(Guid.NewGuid(), challenge.Id, Guid.NewGuid());
        Assert.Equal(challenge.Id, restriction.SessionPlanItemId);
    }

    [Fact]
    public void Evento_del_horario_guarda_plan_y_se_actualiza()
    {
        var planId = Guid.NewGuid();
        var evt = Event.Create(Guid.NewGuid(), Guid.NewGuid(), EventType.Training, "Domingo 9-12", "Cancha 1", Now, Now.AddHours(3), RecurrenceType.Weekly, new[] { 7 }, DateOnly.FromDateTime(Now.AddDays(60).UtcDateTime), Guid.NewGuid(), Now, planId);
        Assert.Equal(EventType.Training, evt.Type);
        Assert.Equal(planId, evt.PlanId);

        evt.Update(EventType.Training, "Domingo 9-12", "Cancha 2", Now.AddHours(1), Now.AddHours(4), RecurrenceType.Weekly, new[] { 7 }, DateOnly.FromDateTime(Now.AddDays(50).UtcDateTime), null, Now.AddMinutes(1));
        Assert.Null(evt.PlanId);
        Assert.Equal("Cancha 2", evt.Location);
        Assert.Equal(2, evt.Version);
        Assert.Throws<ArgumentException>(() => evt.Update(EventType.Training, "x", null, Now, Now.AddHours(1), RecurrenceType.Weekly, new[] { 0 }, DateOnly.FromDateTime(Now.AddDays(10).UtcDateTime), null, Now.AddMinutes(2)));
        Assert.Throws<ArgumentException>(() => evt.Update(EventType.Training, "x", null, Now.AddHours(2), Now.AddHours(1), RecurrenceType.None, null, null, null, Now.AddMinutes(2)));
    }
}

public sealed class InventoryDomainTests
{
    private static readonly DateTimeOffset Now = new(2027, 1, 10, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Articulo_controla_stock_en_entradas_entregas_y_devoluciones()
    {
        var item = InventoryItem.Create(Guid.NewGuid(), Guid.NewGuid(), "Uniforme titular", InventoryKind.Uniform, "M", 10, 15m, null, Guid.NewGuid(), Now);
        Assert.Equal(10, item.QuantityTotal);
        Assert.Equal(10, item.QuantityAvailable);

        item.AddStock(5, Now.AddMinutes(1));
        Assert.Equal(15, item.QuantityAvailable);

        item.RemoveStock(12, Now.AddMinutes(2));
        Assert.Equal(3, item.QuantityAvailable);
        Assert.Equal(15, item.QuantityTotal);

        var ex = Assert.Throws<InvalidOperationException>(() => item.RemoveStock(4, Now.AddMinutes(3)));
        Assert.Contains("stock", ex.Message);

        item.ReturnStock(2, Now.AddMinutes(4));
        Assert.Equal(5, item.QuantityAvailable);

        Assert.Throws<ArgumentException>(() => item.RemoveStock(0, Now.AddMinutes(5)));
        Assert.Throws<ArgumentException>(() => item.AddStock(-1, Now.AddMinutes(6)));
    }

    [Fact]
    public void Articulo_valida_campos_y_movimiento_valida_cantidad()
    {
        Assert.Throws<ArgumentException>(() => InventoryItem.Create(Guid.NewGuid(), Guid.NewGuid(), " ", InventoryKind.Ball, null, 1, null, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => InventoryItem.Create(Guid.NewGuid(), Guid.NewGuid(), "Balón", InventoryKind.Ball, null, -1, null, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => InventoryItem.Create(Guid.NewGuid(), Guid.NewGuid(), "Balón", InventoryKind.Ball, null, 1, -2m, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => InventoryMovement.Create(Guid.NewGuid(), Guid.NewGuid(), InventoryMovementType.Out, 0, Guid.NewGuid(), null, null, Guid.NewGuid(), Now));

        var movement = InventoryMovement.Create(Guid.NewGuid(), Guid.NewGuid(), InventoryMovementType.Out, 1, Guid.NewGuid(), null, " Entrega inicial ", Guid.NewGuid(), Now);
        Assert.Equal(InventoryMovementType.Out, movement.Type);
        Assert.Equal("Entrega inicial", movement.Note);
    }
}
