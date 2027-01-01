using VoleyApp.Domain;

namespace VoleyApp.Domain.Tests;

public sealed class PlanningDomainTests
{
    private static readonly DateTimeOffset Now = new(2027, 1, 10, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Ejercicio_valida_nombre_duracion_y_jugadoras()
    {
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "  ", null, "Tecnica", null, 10, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "Saque", null, "Tecnica", null, 0, null, Guid.NewGuid(), Now));
        Assert.Throws<ArgumentException>(() => Drill.Create(Guid.NewGuid(), "Saque", null, "Tecnica", null, 10, 0, Guid.NewGuid(), Now));

        var drill = Drill.Create(Guid.NewGuid(), " Saque en parejas ", null, null, "Saque", 12, 6, Guid.NewGuid(), Now);
        Assert.Equal("Saque en parejas", drill.Name);
        Assert.Equal("Tecnica", drill.Category);
        Assert.True(drill.IsActive);

        drill.Update("Saque en parejas v2", "Desc", "Tecnica", "Saque", 15, 4, Now.AddMinutes(1));
        Assert.Equal(15, drill.DurationMinutes);
        Assert.Equal(2, drill.Version);
        drill.Deactivate(Now.AddMinutes(2));
        Assert.False(drill.IsActive);
    }

    [Fact]
    public void Item_de_plan_valida_nombre_y_duracion()
    {
        Assert.Throws<ArgumentException>(() => SessionPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), null, "", null, 10, 0, Now));
        Assert.Throws<ArgumentException>(() => SessionPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), null, "Saque", null, 0, 0, Now));

        var item = SessionPlanItem.Create(Guid.NewGuid(), Guid.NewGuid(), null, " Calentamiento ", "5 minutos de trote", 8, 0, Now);
        Assert.Equal("Calentamiento", item.Name);
        Assert.Equal(8, item.DurationMinutes);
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
