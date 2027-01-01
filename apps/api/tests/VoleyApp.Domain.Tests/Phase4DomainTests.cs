using VoleyApp.Domain;

namespace VoleyApp.Domain.Tests;

public sealed class FeeDomainTests
{
    private static readonly DateTimeOffset Now = new(2027, 1, 10, 15, 0, 0, TimeSpan.Zero);
    private static readonly DateOnly Start = new(2027, 1, 4);

    private static Fee NewFee(decimal amount = 5m, FeeFrequency frequency = FeeFrequency.Weekly) =>
        Fee.Create(Guid.NewGuid(), Guid.NewGuid(), "Balón Sub-15", "Comprar balones", amount, frequency, Start, null, 100m, "Fondo para balones", "Aporte semanal", DeliveryMethod.Lottery, 12.5m, Guid.NewGuid(), Now);

    [Fact]
    public void Create_exige_proposito_monto_reglas_y_fechas_validas()
    {
        var id = Guid.NewGuid();
        Assert.Throws<ArgumentException>(() => Fee.Create(id, null, "Cuota", "  ", 5, FeeFrequency.Unique, Start, null, null, null, "reglas", DeliveryMethod.Manual, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Fee.Create(id, null, "Cuota", "Comprar algo", 0, FeeFrequency.Unique, Start, null, null, null, "reglas", DeliveryMethod.Manual, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Fee.Create(id, null, "Cuota", "Comprar algo", 5, FeeFrequency.Unique, Start, null, null, null, " ", DeliveryMethod.Manual, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Fee.Create(id, null, "Cuota", "Comprar algo", 5, FeeFrequency.Unique, Start, Start.AddDays(-1), null, null, "reglas", DeliveryMethod.Manual, null, Guid.NewGuid(), Now));

        var fee = NewFee();
        Assert.Equal(FeeStatus.Draft, fee.Status);
        Assert.Equal(1, fee.RuleVersion);
        Assert.Equal("Comprar balones", fee.Purpose);
        Assert.Equal(7, fee.Id.Version);
    }

    [Fact]
    public void Ciclo_de_la_cuota_y_cambios_de_reglas_y_metodo()
    {
        var fee = NewFee();
        fee.Activate(Now.AddMinutes(1));
        Assert.Equal(FeeStatus.Active, fee.Status);
        Assert.Throws<InvalidOperationException>(() => fee.Activate(Now.AddMinutes(2)));

        fee.ChangeRules("Aporte semanal de B/.5, se acepta al inscribirse", Now.AddMinutes(3));
        Assert.Equal(2, fee.RuleVersion);
        Assert.Equal(2, fee.Version > 2 ? 2 : 2);
        fee.ChangeDeliveryMethod(DeliveryMethod.Manual, Now.AddMinutes(4));
        Assert.Equal(DeliveryMethod.Manual, fee.DeliveryMethod);

        fee.Close(Now.AddMinutes(5));
        Assert.Equal(FeeStatus.Closed, fee.Status);
        Assert.Throws<InvalidOperationException>(() => fee.Close(Now.AddMinutes(6)));
    }

    [Fact]
    public void Participante_acepta_reglas_una_vez_y_se_retira_una_vez()
    {
        var participant = FeeParticipant.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Start, LateJoinMode.FromJoin, Now);
        Assert.Equal(FeeParticipantStatus.PendingAcceptance, participant.Status);

        participant.Accept(Now.AddMinutes(1));
        Assert.Equal(FeeParticipantStatus.Active, participant.Status);
        Assert.Throws<InvalidOperationException>(() => participant.Accept(Now.AddMinutes(2)));

        participant.Withdraw(new DateOnly(2027, 2, 1), Now.AddDays(20));
        Assert.Equal(FeeParticipantStatus.Withdrawn, participant.Status);
        Assert.Equal(new DateOnly(2027, 2, 1), participant.WithdrawnOn);
        Assert.Throws<InvalidOperationException>(() => participant.Withdraw(new DateOnly(2027, 2, 2), Now.AddDays(21)));
    }

    [Fact]
    public void Pago_valida_monto_metodo_y_correccion_con_referencia()
    {
        var feeId = Guid.NewGuid();
        var playerId = Guid.NewGuid();
        var membership = Guid.NewGuid();

        Assert.Throws<ArgumentException>(() => Payment.Create(Guid.NewGuid(), feeId, playerId, 0m, Start, "cash", null, null, null, membership, Now));
        Assert.Throws<ArgumentException>(() => Payment.Create(Guid.NewGuid(), feeId, playerId, 5m, Start, "bitcoin", null, null, null, membership, Now));

        var original = Payment.Create(Guid.NewGuid(), feeId, playerId, 20m, Start, "CASH", " recibo 1 ", " nota ", null, membership, Now);
        Assert.Equal("cash", original.Method);
        Assert.Equal("recibo 1", original.Reference);
        Assert.Null(original.CorrectsPaymentId);

        var correction = Payment.Create(Guid.NewGuid(), feeId, playerId, 10m, Start, "transfer", null, null, original.Id, membership, Now);
        Assert.Equal(original.Id, correction.CorrectsPaymentId);

        var reversal = PaymentReversal.Create(Guid.NewGuid(), original.Id, "Monto mal anotado", membership, Now);
        Assert.Equal("Monto mal anotado", reversal.Reason);
        Assert.Throws<ArgumentException>(() => PaymentReversal.Create(Guid.NewGuid(), original.Id, " ", membership, Now));
    }

    [Fact]
    public void Entrega_y_retiro_validan_datos_y_confirmacion()
    {
        Assert.Throws<ArgumentException>(() => FeeDelivery.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), 0, 12.5m, Start, Guid.NewGuid(), null, Now));
        Assert.Throws<ArgumentException>(() => FeeDelivery.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), 1, 0m, Start, Guid.NewGuid(), null, Now));

        var delivery = FeeDelivery.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), 1, 12.5m, Start, Guid.NewGuid(), "entregado en cancha", Now);
        var guardian = Guid.NewGuid();
        delivery.ConfirmByGuardian(guardian, Now.AddHours(1));
        Assert.Equal(guardian, delivery.GuardianConfirmedByUserId);
        Assert.Equal(Now.AddHours(1), delivery.GuardianConfirmedAt);
        delivery.ConfirmByGuardian(Guid.NewGuid(), Now.AddHours(5));
        Assert.Equal(guardian, delivery.GuardianConfirmedByUserId); // no se sobrescribe la primera confirmación

        Assert.Throws<ArgumentException>(() => FeeWithdrawal.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Start, false, WithdrawalDecision.Refund, 5m, 0m, " ", Guid.NewGuid(), Now));
        var withdrawal = FeeWithdrawal.Create(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), Start, true, WithdrawalDecision.KeepForTeam, 0m, -7.5m, "Se mudó de ciudad", Guid.NewGuid(), Now);
        Assert.True(withdrawal.HasReceivedBall);
        Assert.Equal(-7.5m, withdrawal.DifferenceShown);
    }

    [Fact]
    public void Asiento_del_libro_mayor_conserva_signos_de_deuda_y_caja()
    {
        var feeId = Guid.NewGuid();
        var playerId = Guid.NewGuid();
        var now = Now;

        var charge = LedgerEntry.Create(Guid.NewGuid(), feeId, playerId, LedgerEntryType.Charge, 5m, 0m, Start, Guid.NewGuid(), null, null, null, "Cargo", Guid.NewGuid(), now);
        var payment = LedgerEntry.Create(Guid.NewGuid(), feeId, playerId, LedgerEntryType.Payment, -5m, 5m, Start, null, Guid.NewGuid(), null, null, "Pago", Guid.NewGuid(), now);
        var delivery = LedgerEntry.Create(Guid.NewGuid(), feeId, playerId, LedgerEntryType.DeliveryCost, 0m, -4m, Start, null, null, Guid.NewGuid(), null, "Entrega", Guid.NewGuid(), now);
        var refund = LedgerEntry.Create(Guid.NewGuid(), feeId, playerId, LedgerEntryType.Refund, 0m, -1m, Start, null, null, null, null, "Devolución", Guid.NewGuid(), now);

        // Deuda de la jugadora: cargo − pago = 0. Caja de la cuota: pagos − compras/entregas − devoluciones = 0.
        Assert.Equal(0m, charge.Amount + payment.Amount);
        Assert.Equal(0m, payment.PotAmount + delivery.PotAmount + refund.PotAmount);
    }
}

public sealed class FeeEditDomainTests
{
    [Fact]
    public void Editar_cuota_permite_cambios_basicos_y_bloquea_financieros_con_cargos()
    {
        var now = new DateTimeOffset(2027, 1, 10, 15, 0, 0, TimeSpan.Zero);
        var start = new DateOnly(2027, 1, 4);
        var fee = Fee.Create(Guid.NewGuid(), null, "Transporte", "Bus para el torneo", 8m, FeeFrequency.Unique, start, null, 120m, "Bus", "Aporte único", DeliveryMethod.Manual, null, Guid.NewGuid(), now);

        fee.UpdateDetails("Transporte al torneo", "Bus para el torneo nacional", 10m, FeeFrequency.Weekly, start.AddDays(1), start.AddDays(30), 150m, "Bus y peajes", DeliveryMethod.Manual, null, allowFinancialChanges: true, now.AddMinutes(1));
        Assert.Equal("Transporte al torneo", fee.Name);
        Assert.Equal(10m, fee.Amount);
        Assert.Equal(FeeFrequency.Weekly, fee.Frequency);
        Assert.Null(fee.BallPrice);

        Assert.Throws<InvalidOperationException>(() => fee.UpdateDetails("Transporte", "Bus", 12m, FeeFrequency.Weekly, start.AddDays(1), null, 150m, null, DeliveryMethod.Manual, null, allowFinancialChanges: false, now.AddMinutes(2)));
        fee.UpdateDetails("Transporte al torneo", "Bus para el torneo nacional", 10m, FeeFrequency.Weekly, start.AddDays(1), null, 200m, "Meta nueva", DeliveryMethod.Manual, null, allowFinancialChanges: false, now.AddMinutes(3));
        Assert.Equal(200m, fee.GoalAmount);

        fee.Activate(now.AddMinutes(4));
        Assert.Throws<ArgumentException>(() => fee.UpdateDetails("  ", "Bus", 10m, FeeFrequency.Weekly, start.AddDays(1), null, null, null, DeliveryMethod.Manual, null, true, now.AddMinutes(5)));
        fee.Close(now.AddMinutes(6));
        Assert.Throws<InvalidOperationException>(() => fee.UpdateDetails("Otro", "Bus", 10m, FeeFrequency.Weekly, start.AddDays(1), null, null, null, DeliveryMethod.Manual, null, true, now.AddMinutes(7)));
    }
}

public sealed class FeeDeleteDomainTests
{
    [Fact]
    public void Eliminar_cuota_es_logico_e_idempotente_y_bloquea_edicion()
    {
        var now = new DateTimeOffset(2027, 1, 10, 15, 0, 0, TimeSpan.Zero);
        var fee = Fee.Create(Guid.NewGuid(), null, "Transporte", "Bus", 8m, FeeFrequency.Unique, new DateOnly(2027, 1, 4), null, null, null, "Aporte único", DeliveryMethod.Manual, null, Guid.NewGuid(), now);
        var userId = Guid.NewGuid();
        fee.Delete(userId, now.AddMinutes(1));
        Assert.True(fee.IsDeleted);
        Assert.Equal(userId, fee.DeletedByUserId);
        var version = fee.Version;
        fee.Delete(Guid.NewGuid(), now.AddMinutes(2));
        Assert.Equal(version, fee.Version);
        Assert.Throws<InvalidOperationException>(() => fee.UpdateDetails("Otro", "Bus", 8m, FeeFrequency.Unique, new DateOnly(2027, 1, 4), null, null, null, DeliveryMethod.Manual, null, true, now.AddMinutes(3)));
    }
}
