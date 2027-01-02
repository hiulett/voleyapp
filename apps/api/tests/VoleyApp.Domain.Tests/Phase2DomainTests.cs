using VoleyApp.Domain;

namespace VoleyApp.Domain.Tests;

public sealed class StatsCalculatorTests
{
    [Fact]
    public void Sin_intentos_los_indicadores_son_null_y_attempts_cero()
    {
        var result = StatsCalculator.Compute(ActionAggregate.Empty);

        Assert.Null(result.ServeQuality.Value);
        Assert.Null(result.ServeAcesPct.Value);
        Assert.Null(result.ServeErrorPct.Value);
        Assert.Null(result.ReceptionAverage.Value);
        Assert.Null(result.ReceptionPerfectPct.Value);
        Assert.Null(result.AttackEfficiency.Value);
        Assert.Null(result.DefenseEffectiveness.Value);
        Assert.Equal(0, result.ServeQuality.Attempts);
        Assert.Equal(0, result.AttackEfficiency.Attempts);
    }

    [Fact]
    public void Formulas_de_saque_y_recepcion_coinciden_con_el_requerimiento()
    {
        var actions = new (Fundamental, int)[]
        {
            (Fundamental.Serve, 4), (Fundamental.Serve, 2), (Fundamental.Serve, 0), (Fundamental.Serve, 4),
            (Fundamental.Reception, 3), (Fundamental.Reception, 2), (Fundamental.Reception, 1)
        };

        var result = StatsCalculator.Compute(ActionAggregate.FromActions(actions));

        Assert.Equal(2.5m, result.ServeQuality.Value);          // (4+2+0+4)/4
        Assert.Equal(50m, result.ServeAcesPct.Value);          // 2/4 * 100
        Assert.Equal(25m, result.ServeErrorPct.Value);         // 1/4 * 100
        Assert.Equal(2m, result.ReceptionAverage.Value);       // (3+2+1)/3
        Assert.Equal(100m / 3m, result.ReceptionPerfectPct.Value!.Value, 10); // 1/3 * 100
        Assert.Equal(4, result.ServeQuality.Attempts);
        Assert.Equal(3, result.ReceptionAverage.Attempts);
    }

    [Fact]
    public void Eficiencia_de_ataque_y_efectividad_de_defensa()
    {
        var actions = new (Fundamental, int)[]
        {
            (Fundamental.Attack, 2), (Fundamental.Attack, 2), (Fundamental.Attack, 0), (Fundamental.Attack, 1),
            (Fundamental.Defense, 1), (Fundamental.Defense, 1), (Fundamental.Defense, 1), (Fundamental.Defense, 0)
        };

        var result = StatsCalculator.Compute(ActionAggregate.FromActions(actions));

        Assert.Equal(0.25m, result.AttackEfficiency.Value);   // (2 - 1) / 4
        Assert.Equal(75m, result.DefenseEffectiveness.Value);  // 3 / 4 * 100
        Assert.Equal(4, result.AttackEfficiency.Attempts);
        Assert.Equal(4, result.DefenseEffectiveness.Attempts);
    }

    [Fact]
    public void Indicadores_sin_intentos_de_un_fundamento_quedan_null_aunque_haya_otros()
    {
        var result = StatsCalculator.Compute(ActionAggregate.FromActions([(Fundamental.Attack, 2)]));

        Assert.Equal(1m, result.AttackEfficiency.Value);
        Assert.Null(result.ServeQuality.Value);
        Assert.Null(result.ReceptionAverage.Value);
        Assert.Null(result.DefenseEffectiveness.Value);
    }

    [Fact]
    public void Asistencia_excluye_excusas_del_denominador_y_es_null_sin_convocatorias_validas()
    {
        Assert.Equal(60m, StatsCalculator.AttendancePercent(present: 2, late: 1, excused: 1, calledUp: 6)); // 3 / (6-1) * 100
        Assert.Null(StatsCalculator.AttendancePercent(present: 0, late: 0, excused: 5, calledUp: 5));
        Assert.Null(StatsCalculator.AttendancePercent(present: 0, late: 0, excused: 0, calledUp: 0));
        Assert.Equal(50m, StatsCalculator.AttendancePercent(present: 1, late: 1, excused: 0, calledUp: 4));
    }
}

public sealed class SessionDomainTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Sesion_programada_se_inicia_y_cierra()
    {
        Assert.Throws<ArgumentException>(() =>
            Session.Create(Guid.NewGuid(), Guid.NewGuid(), Now, Now, false, null, null, Guid.NewGuid(), Now));

        var session = Session.Create(Guid.NewGuid(), Guid.NewGuid(), Now.AddDays(1), Now.AddDays(1).AddHours(2), false, "Llevar balones", null, Guid.NewGuid(), Now, id: Guid.NewGuid());
        Assert.Equal(SessionStatus.Planned, session.Status);
        Assert.Null(session.StartedAt);
        Assert.Throws<InvalidOperationException>(() => session.Close(Guid.NewGuid(), Now));

        session.Start(Now.AddDays(1));
        Assert.Equal(SessionStatus.InProgress, session.Status);
        Assert.NotNull(session.StartedAt);

        session.Close(Guid.NewGuid(), Now.AddDays(1).AddHours(2));
        Assert.Equal(SessionStatus.Completed, session.Status);
        Assert.NotNull(session.ClosedAt);
        Assert.Throws<InvalidOperationException>(() => session.Close(Guid.NewGuid(), Now.AddDays(1).AddHours(3)));

        session.Reopen(Now.AddDays(2));
        Assert.Equal(SessionStatus.InProgress, session.Status);
        Assert.Null(session.ClosedAt);

        session.Close(Guid.NewGuid(), Now.AddDays(2).AddHours(1));
        Assert.Equal(SessionStatus.Completed, session.Status);
    }

    [Fact]
    public void Sesion_para_ahora_queda_en_curso_y_se_puede_cancelar_si_esta_programada()
    {
        var nowSession = Session.Create(Guid.NewGuid(), Guid.NewGuid(), Now, Now.AddMinutes(90), true, null, null, Guid.NewGuid(), Now);
        Assert.Equal(SessionStatus.InProgress, nowSession.Status);
        Assert.Throws<InvalidOperationException>(() => nowSession.Cancel(Now));

        var planned = Session.Create(Guid.NewGuid(), Guid.NewGuid(), Now.AddDays(2), Now.AddDays(2).AddHours(1), false, null, null, Guid.NewGuid(), Now);
        planned.Cancel(Now);
        Assert.Equal(SessionStatus.Cancelled, planned.Status);
        Assert.Throws<InvalidOperationException>(() => planned.Start(Now));
    }

    [Fact]
    public void Partido_es_entidad_propia_con_rival_marcador_y_ciclo()
    {
        Assert.Throws<ArgumentException>(() =>
            Match.Create(Guid.NewGuid(), Guid.NewGuid(), " ", null, Now, Now.AddHours(2), false, null, Guid.NewGuid(), Now));

        var match = Match.Create(Guid.NewGuid(), Guid.NewGuid(), "Rival FC", "Cancha 1", Now.AddDays(3), Now.AddDays(3).AddHours(2), false, null, Guid.NewGuid(), Now);
        Assert.Equal(MatchStatus.Planned, match.Status);

        match.Start(Now.AddDays(3));
        Assert.Equal(MatchStatus.InProgress, match.Status);
        match.UpdateDetails("Rival FC", "Cancha 1", Now.AddDays(3), Now.AddDays(3).AddHours(2), null, "[[25,20],[25,18]]", 3, 0, Now.AddDays(3).AddHours(1));
        Assert.Equal("Rival FC", match.Opponent);
        Assert.Equal(3, match.TeamScore);
        match.Close(Guid.NewGuid(), Now.AddDays(3).AddHours(2));
        Assert.Equal(MatchStatus.Played, match.Status);
        match.Reopen(Now.AddDays(3).AddHours(3));
        Assert.Equal(MatchStatus.InProgress, match.Status);
    }

    [Fact]
    public void ActionEntry_valida_la_escala_por_fundamento_y_se_anula_una_sola_vez()
    {
        var academy = Guid.NewGuid();
        var sessionId = Guid.NewGuid();
        var playerId = Guid.NewGuid();
        Assert.Throws<ArgumentException>(() => ActionEntry.Create(Guid.NewGuid(), academy, sessionId, null, null, playerId, Fundamental.Serve, 5, null, Now, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => ActionEntry.Create(Guid.NewGuid(), academy, sessionId, null, null, playerId, Fundamental.Reception, 4, null, Now, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => ActionEntry.Create(Guid.NewGuid(), academy, sessionId, null, null, playerId, Fundamental.Defense, 2, null, Now, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => ActionEntry.Create(Guid.NewGuid(), academy, sessionId, null, null, playerId, Fundamental.Attack, -1, null, Now, Guid.NewGuid(), Now));
        // Debe pertenecer a una práctica o a un partido (exactamente uno).
        Assert.Throws<ArgumentException>(() => ActionEntry.Create(Guid.NewGuid(), academy, null, null, null, playerId, Fundamental.Serve, 4, null, Now, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => ActionEntry.Create(Guid.NewGuid(), academy, sessionId, Guid.NewGuid(), null, playerId, Fundamental.Serve, 4, null, Now, Guid.NewGuid(), Now));

        var entry = ActionEntry.Create(Guid.NewGuid(), academy, sessionId, null, null, playerId, Fundamental.Serve, 4, "Zona 1", Now, Guid.NewGuid(), Now);
        var voidedAt = Now.AddMinutes(1);
        entry.Void(Guid.NewGuid(), "mal tipeada", voidedAt);
        Assert.Equal(voidedAt, entry.VoidedAt);
        Assert.Equal("mal tipeada", entry.VoidReason);

        // Anular dos veces no cambia la evidencia original.
        entry.Void(Guid.NewGuid(), "otra", Now.AddMinutes(2));
        Assert.Equal(voidedAt, entry.VoidedAt);
        Assert.Equal("mal tipeada", entry.VoidReason);
    }

    [Fact]
    public void EffortEntry_exige_rango_1_a_10()
    {
        var academy = Guid.NewGuid();
        var sessionId = Guid.NewGuid();
        var playerId = Guid.NewGuid();
        Assert.Throws<ArgumentException>(() => EffortEntry.Create(academy, sessionId, null, playerId, 0, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => EffortEntry.Create(academy, sessionId, null, playerId, 11, Guid.NewGuid(), Now));

        var effort = EffortEntry.Create(academy, sessionId, null, playerId, 7, Guid.NewGuid(), Now);
        effort.Update(8, Guid.NewGuid(), Now.AddMinutes(1));
        Assert.Equal(8, effort.Effort);
        Assert.Equal(2, effort.Version);
        effort.Update(8, Guid.NewGuid(), Now.AddMinutes(2));
        Assert.Equal(2, effort.Version); // mismo valor: no incrementa versión
    }

    [Fact]
    public void Convocatoria_llamada_cambia_version()
    {
        var sp = SessionPlayer.CreateForSession(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        Assert.True(sp.CalledUp);
        sp.SetCalledUp(false);
        Assert.False(sp.CalledUp);
        Assert.Equal(2, sp.Version);
        sp.SetCalledUp(false);
        Assert.Equal(2, sp.Version);

        var forMatch = SessionPlayer.CreateForMatch(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid());
        Assert.Null(forMatch.SessionId);
        Assert.NotNull(forMatch.MatchId);
    }
}

public sealed class CalendarDomainTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Evento_semanal_exige_dias_validos_y_fecha_fin()
    {
        Assert.Throws<ArgumentException>(() => Event.Create(Guid.NewGuid(), Guid.NewGuid(), EventType.Practice, "Práctica", null, Now, Now.AddHours(2), RecurrenceType.Weekly, null, new DateOnly(2027, 2, 1), Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Event.Create(Guid.NewGuid(), Guid.NewGuid(), EventType.Practice, "Práctica", null, Now, Now.AddHours(2), RecurrenceType.Weekly, [0, 8], new DateOnly(2027, 2, 1), Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Event.Create(Guid.NewGuid(), Guid.NewGuid(), EventType.Practice, "Práctica", null, Now, Now.AddHours(2), RecurrenceType.Weekly, [1], null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Event.Create(Guid.NewGuid(), Guid.NewGuid(), EventType.Practice, "Práctica", null, Now, Now, RecurrenceType.None, null, null, Guid.NewGuid(), Now));
    }

    [Fact]
    public void Evento_semanal_guarda_dias_ordenados_y_sin_duplicados()
    {
        var evt = Event.Create(Guid.NewGuid(), Guid.NewGuid(), EventType.Practice, " Práctica ", " Cancha 1 ", Now, Now.AddHours(2), RecurrenceType.Weekly, [3, 1, 3], new DateOnly(2027, 2, 1), Guid.NewGuid(), Now);

        Assert.Equal("1,3", evt.RecurrenceDays);
        Assert.Equal([1, 3], evt.GetRecurrenceDays());
        Assert.Equal("Práctica", evt.Title);
        Assert.Equal("Cancha 1", evt.Location);
    }

    [Fact]
    public void Ocurrencia_cancelada_no_se_reprograma_y_una_reprogramacion_exige_motivo()
    {
        var occurrence = EventOccurrence.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Now, Now.AddHours(2), null, Now);

        Assert.Throws<ArgumentException>(() => occurrence.Reschedule(Now.AddHours(1), Now.AddHours(3), " ", Now));
        occurrence.Reschedule(Now.AddHours(1), Now.AddHours(3), "Lluvia", Now.AddMinutes(1));
        Assert.Equal(OccurrenceStatus.Changed, occurrence.Status);
        Assert.Equal("Lluvia", occurrence.ChangeReason);

        occurrence.Cancel("Suspendida", Now.AddMinutes(2));
        Assert.Equal(OccurrenceStatus.Cancelled, occurrence.Status);
        Assert.Throws<InvalidOperationException>(() => occurrence.Reschedule(Now.AddDays(1), Now.AddDays(1).AddHours(2), "x", Now.AddMinutes(3)));
    }
}
