using VoleyApp.Domain;

namespace VoleyApp.Domain.Tests;

public sealed class GoalProgressCalculatorTests
{
    private static readonly DateOnly Due = new(2027, 3, 31);
    private static readonly DateOnly Today = new(2027, 3, 1);

    [Fact]
    public void Sin_datos_el_avance_es_null_y_no_se_marca_lograda()
    {
        var p = GoalProgressCalculator.Evaluate(2m, 3m, MetricDirection.HigherBetter, null, Due, Today);

        Assert.Null(p.CurrentValue);
        Assert.Null(p.ProgressPercent);
        Assert.False(p.Achieved);
        Assert.Equal(PlayerGoalStatus.Active, p.EffectiveStatus);
    }

    [Fact]
    public void Meta_mayor_es_mejor_calcula_porcentaje_y_logro()
    {
        var half = GoalProgressCalculator.Evaluate(2m, 3m, MetricDirection.HigherBetter, 2.5m, Due, Today);
        Assert.Equal(50m, half.ProgressPercent);
        Assert.False(half.Achieved);
        Assert.Equal(PlayerGoalStatus.Active, half.EffectiveStatus);

        var done = GoalProgressCalculator.Evaluate(2m, 3m, MetricDirection.HigherBetter, 3.2m, Due, Today);
        Assert.True(done.Achieved);
        Assert.Equal(100m, done.ProgressPercent);
        Assert.Equal(PlayerGoalStatus.Achieved, done.EffectiveStatus);

        var worse = GoalProgressCalculator.Evaluate(2m, 3m, MetricDirection.HigherBetter, 1.5m, Due, Today);
        Assert.Equal(0m, worse.ProgressPercent);
    }

    [Fact]
    public void Meta_menor_es_mejor_se_invierte_correctamente()
    {
        var half = GoalProgressCalculator.Evaluate(10m, 5m, MetricDirection.LowerBetter, 7.5m, Due, Today);
        Assert.Equal(50m, half.ProgressPercent);
        Assert.False(half.Achieved);

        var done = GoalProgressCalculator.Evaluate(10m, 5m, MetricDirection.LowerBetter, 4.8m, Due, Today);
        Assert.True(done.Achieved);
        Assert.Equal(100m, done.ProgressPercent);
    }

    [Fact]
    public void Si_vencio_sin_lograrse_queda_Missed_y_la_racha_no_se_pierde()
    {
        var missed = GoalProgressCalculator.Evaluate(2m, 3m, MetricDirection.HigherBetter, 2.6m, new DateOnly(2027, 2, 28), Today);
        Assert.Equal(PlayerGoalStatus.Missed, missed.EffectiveStatus);
        Assert.False(missed.Achieved);

        // Aunque haya vencido, si el valor actual alcanza el objetivo se considera lograda.
        var late = GoalProgressCalculator.Evaluate(2m, 3m, MetricDirection.HigherBetter, 3.1m, new DateOnly(2027, 2, 28), Today);
        Assert.Equal(PlayerGoalStatus.Achieved, late.EffectiveStatus);
        Assert.True(late.Achieved);
    }
}

public sealed class PlayerGoalTests
{
    private static readonly DateTimeOffset Now = new(2027, 1, 5, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Create_valida_indicador_fechas_y_valores()
    {
        var academy = Guid.NewGuid();
        var player = Guid.NewGuid();
        var user = Guid.NewGuid();

        Assert.Throws<ArgumentException>(() => PlayerGoal.Create(academy, player, "inventado", null, 1, 2, MetricDirection.HigherBetter, new DateOnly(2027, 1, 5), new DateOnly(2027, 2, 5), null, user, Now));
        Assert.Throws<ArgumentException>(() => PlayerGoal.Create(academy, player, MetricCodes.PhysicalTest, null, 1, 2, MetricDirection.HigherBetter, new DateOnly(2027, 1, 5), new DateOnly(2027, 2, 5), null, user, Now));
        Assert.Throws<ArgumentException>(() => PlayerGoal.Create(academy, player, MetricCodes.ReceptionAvg, null, 2, 2, MetricDirection.HigherBetter, new DateOnly(2027, 1, 5), new DateOnly(2027, 2, 5), null, user, Now));
        Assert.Throws<ArgumentException>(() => PlayerGoal.Create(academy, player, MetricCodes.ReceptionAvg, null, 2, 3, MetricDirection.HigherBetter, new DateOnly(2027, 1, 5), new DateOnly(2027, 1, 5), null, user, Now));

        var goal = PlayerGoal.Create(academy, player, MetricCodes.ReceptionAvg, null, 2m, 3m, MetricDirection.LowerBetter, new DateOnly(2027, 1, 5), new DateOnly(2027, 2, 5), "  mejorar recepción ", user, Now);
        Assert.Equal(MetricDirection.HigherBetter, goal.Direction); // se normaliza según baseline → target
        Assert.Equal(PlayerGoalStatus.Active, goal.Status);
        Assert.Equal("mejorar recepción", goal.Notes);
        Assert.Equal(7, goal.Id.Version);
    }

    [Fact]
    public void MarkAchieved_es_idempotente_y_Cancel_no_se_repite()
    {
        var goal = PlayerGoal.Create(Guid.NewGuid(), Guid.NewGuid(), MetricCodes.ServeQuality, null, 2, 3, MetricDirection.HigherBetter, new DateOnly(2027, 1, 5), new DateOnly(2027, 2, 5), null, Guid.NewGuid(), Now);

        goal.MarkAchieved(Now.AddDays(1));
        var version = goal.Version;
        goal.MarkAchieved(Now.AddDays(2));
        Assert.Equal(version, goal.Version);
        Assert.Equal(Now.AddDays(1), goal.AchievedAt);

        goal.Cancel(Now.AddDays(3));
        Assert.Equal(PlayerGoalStatus.Cancelled, goal.Status);
        Assert.Throws<InvalidOperationException>(() => goal.Cancel(Now.AddDays(4)));
    }

    [Fact]
    public void Update_reactiva_una_meta_vencida()
    {
        var goal = PlayerGoal.Create(Guid.NewGuid(), Guid.NewGuid(), MetricCodes.AttackEfficiency, null, 0.2m, 0.4m, MetricDirection.HigherBetter, new DateOnly(2027, 1, 5), new DateOnly(2027, 2, 5), null, Guid.NewGuid(), Now);
        goal.MarkMissed(Now.AddDays(2));
        Assert.Equal(PlayerGoalStatus.Missed, goal.Status);

        goal.Update(0.5m, new DateOnly(2027, 3, 1), "nueva fecha", Now.AddDays(3));
        Assert.Equal(PlayerGoalStatus.Active, goal.Status);
        Assert.Equal(0.5m, goal.TargetValue);
        Assert.Equal(new DateOnly(2027, 3, 1), goal.DueDate);
    }
}

public sealed class BadgeAndStreakTests
{
    private static readonly DateTimeOffset Now = new(2027, 1, 5, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Racha_mas_larga_se_corta_con_la_calificacion_baja()
    {
        Assert.Equal(4, StreakCalculator.LongestStreak([1, 2, 0, 3, 4, 2, 1], 1));
        Assert.Equal(3, StreakCalculator.LongestStreak([1, 2, 0, 3, 4, 2, 1], 2)); // 3,4,2 (el 1 corta la racha)
        Assert.Equal(0, StreakCalculator.LongestStreak([], 1));
        Assert.Equal(0, StreakCalculator.LongestStreak([0, 0, 0], 1));
        Assert.Equal(3, StreakCalculator.LongestStreak([4, 4, 4], 4));
    }

    [Fact]
    public void Insignia_requiere_motivo_y_JugadoraDeLaSemana_exige_lunes()
    {
        Assert.Throws<ArgumentException>(() => PlayerBadge.Award(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), null, "  ", null, Now));

        Assert.Throws<ArgumentException>(() => PlayerOfWeek.Create(Guid.NewGuid(), Guid.NewGuid(), new DateOnly(2027, 1, 5), Guid.NewGuid(), "Buena semana", Guid.NewGuid(), null, Now)); // martes
        Assert.Throws<ArgumentException>(() => PlayerOfWeek.Create(Guid.NewGuid(), Guid.NewGuid(), new DateOnly(2027, 1, 4), Guid.NewGuid(), " ", Guid.NewGuid(), null, Now)); // lunes sin motivo

        var potw = PlayerOfWeek.Create(Guid.NewGuid(), Guid.NewGuid(), new DateOnly(2027, 1, 4), Guid.NewGuid(), "Mejoró su saque", Guid.NewGuid(), null, Now);
        Assert.Equal(new DateOnly(2027, 1, 4), potw.WeekStart);
        Assert.Equal(Now, potw.PublishedAt);
    }

    [Fact]
    public void Actitud_valida_rango_1_a_5()
    {
        Assert.Throws<ArgumentException>(() => AttitudeEntry.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), 0, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => AttitudeEntry.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), 6, null, Guid.NewGuid(), Now));

        var entry = AttitudeEntry.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), 4, " buena actitud ", Guid.NewGuid(), Now);
        Assert.Equal(4, entry.Score);
        Assert.Equal("buena actitud", entry.Note);
        entry.Update(5, "excelente", Guid.NewGuid(), Now.AddMinutes(1));
        Assert.Equal(5, entry.Score);
        Assert.Equal(2, entry.Version);
    }

    [Fact]
    public void Notificacion_se_marca_leida_una_vez()
    {
        var n = Notification.Create(Guid.NewGuid(), Guid.NewGuid(), "badge_awarded", "¡Nueva insignia!", "Cuerpo", null, "k1", Now);
        Assert.Null(n.ReadAt);
        n.MarkRead(Now.AddMinutes(1));
        n.MarkRead(Now.AddMinutes(5));
        Assert.Equal(Now.AddMinutes(1), n.ReadAt);
    }
}
