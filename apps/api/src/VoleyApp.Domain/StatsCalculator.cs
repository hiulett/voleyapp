namespace VoleyApp.Domain;

/// <summary>Conteos crudos de acciones no anuladas de una jugadora en un periodo.</summary>
public sealed record ActionAggregate(
    int ServeCount,
    int ServeRatingSum,
    int ServeAces,
    int ServeErrors,
    int ReceptionCount,
    int ReceptionRatingSum,
    int ReceptionPerfect,
    int AttackAttempts,
    int AttackPoints,
    int AttackErrors,
    int SetAttempts,
    int SetAssists,
    int SetContinues,
    int SetFaults,
    int BlockAttempts,
    int BlockPoints,
    int BlockTouches,
    int BlockErrors,
    int DefenseAttempts,
    int DefenseDigs)
{
    public static ActionAggregate Empty { get; } = new(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);

    public static ActionAggregate FromActions(IEnumerable<(Fundamental Fundamental, int Rating)> actions)
    {
        int serveCount = 0, serveSum = 0, aces = 0, serveErrors = 0;
        int recCount = 0, recSum = 0, perfect = 0;
        int atk = 0, atkPts = 0, atkErr = 0;
        int set = 0, setAssists = 0, setCont = 0, setFaults = 0;
        int block = 0, blockPts = 0, blockTouches = 0, blockErr = 0;
        int def = 0, digs = 0;

        foreach (var (fundamental, rating) in actions)
        {
            switch (fundamental)
            {
                case Fundamental.Serve:
                    serveCount++;
                    serveSum += rating;
                    if (rating == 4) aces++;
                    if (rating == 0) serveErrors++;
                    break;
                case Fundamental.Reception:
                    recCount++;
                    recSum += rating;
                    if (rating == 3) perfect++;
                    break;
                case Fundamental.Attack:
                    atk++;
                    if (rating == 2) atkPts++;
                    else if (rating == 0) atkErr++;
                    break;
                case Fundamental.Set:
                    set++;
                    if (rating == 2) setAssists++;
                    else if (rating == 1) setCont++;
                    else setFaults++;
                    break;
                case Fundamental.Block:
                    block++;
                    if (rating == 2) blockPts++;
                    else if (rating == 1) blockTouches++;
                    else blockErr++;
                    break;
                case Fundamental.Defense:
                    def++;
                    if (rating == 1) digs++;
                    break;
            }
        }

        return new ActionAggregate(
            serveCount, serveSum, aces, serveErrors,
            recCount, recSum, perfect,
            atk, atkPts, atkErr,
            set, setAssists, setCont, setFaults,
            block, blockPts, blockTouches, blockErr,
            def, digs);
    }
}

/// <summary>Valor de un indicador. <c>Value</c> es null cuando no hay intentos: la app muestra «sin datos», nunca 0.</summary>
public sealed record IndicatorValue(decimal? Value, int Attempts);

public sealed record StatIndicators(
    IndicatorValue ServeQuality,
    IndicatorValue ServeAcesPct,
    IndicatorValue ServeErrorPct,
    IndicatorValue ReceptionAverage,
    IndicatorValue ReceptionPerfectPct,
    IndicatorValue AttackEfficiency,
    IndicatorValue DefenseEffectiveness);

/// <summary>Fórmulas del requerimiento §5.3. Si el denominador es 0 el resultado es null.</summary>
public static class StatsCalculator
{
    public static StatIndicators Compute(ActionAggregate c)
    {
        var serveQuality = Ratio(c.ServeRatingSum, c.ServeCount);
        var serveAces = Percent(c.ServeAces, c.ServeCount);
        var serveErrors = Percent(c.ServeErrors, c.ServeCount);
        var receptionAvg = Ratio(c.ReceptionRatingSum, c.ReceptionCount);
        var receptionPerfect = Percent(c.ReceptionPerfect, c.ReceptionCount);
        decimal? attackEfficiency = c.AttackAttempts == 0 ? null : (decimal)(c.AttackPoints - c.AttackErrors) / c.AttackAttempts;
        var defense = Percent(c.DefenseDigs, c.DefenseAttempts);

        return new StatIndicators(
            new IndicatorValue(serveQuality, c.ServeCount),
            new IndicatorValue(serveAces, c.ServeCount),
            new IndicatorValue(serveErrors, c.ServeCount),
            new IndicatorValue(receptionAvg, c.ReceptionCount),
            new IndicatorValue(receptionPerfect, c.ReceptionCount),
            new IndicatorValue(attackEfficiency, c.AttackAttempts),
            new IndicatorValue(defense, c.DefenseAttempts));
    }

    /// <summary>Asistencia: sesiones asistidas (presente o tarde) ÷ sesiones convocadas (sin excusas) × 100.</summary>
    public static decimal? AttendancePercent(int present, int late, int excused, int calledUp)
    {
        var denominator = calledUp - excused;
        if (denominator <= 0)
        {
            return null;
        }

        return (decimal)(present + late) / denominator * 100m;
    }

    private static decimal? Ratio(decimal numerator, int denominator)
    {
        if (denominator == 0)
        {
            return null;
        }

        return numerator / denominator;
    }

    private static decimal? Percent(int numerator, int denominator)
    {
        if (denominator == 0)
        {
            return null;
        }

        return (decimal)numerator / denominator * 100m;
    }
}
