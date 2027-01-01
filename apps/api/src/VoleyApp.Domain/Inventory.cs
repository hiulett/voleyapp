namespace VoleyApp.Domain;

public enum InventoryKind
{
    Uniform,
    Ball,
    Equipment,
    Other
}

public enum InventoryMovementType
{
    In,
    Out,
    Return
}

/// <summary>Artículo del inventario del equipo (uniformes por talla, balones, equipo). Controla stock disponible.</summary>
public sealed class InventoryItem
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid TeamId { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public InventoryKind Kind { get; private set; }
    public string? Size { get; private set; }
    public int QuantityTotal { get; private set; }
    public int QuantityAvailable { get; private set; }
    public decimal? UnitCost { get; private set; }
    public string? Notes { get; private set; }
    public bool IsActive { get; private set; }
    public Guid CreatedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private InventoryItem()
    {
    }

    public static InventoryItem Create(
        Guid academyId,
        Guid teamId,
        string name,
        InventoryKind kind,
        string? size,
        int quantity,
        decimal? unitCost,
        string? notes,
        Guid createdByUserId,
        DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del artículo es obligatorio.", nameof(name));
        }

        if (quantity < 0)
        {
            throw new ArgumentException("La cantidad no puede ser negativa.", nameof(quantity));
        }

        if (unitCost is < 0)
        {
            throw new ArgumentException("El costo unitario no puede ser negativo.", nameof(unitCost));
        }

        return new InventoryItem
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            TeamId = teamId,
            Name = name.Trim(),
            Kind = kind,
            Size = Clean(size),
            QuantityTotal = quantity,
            QuantityAvailable = quantity,
            UnitCost = unitCost,
            Notes = Clean(notes),
            IsActive = true,
            CreatedByUserId = createdByUserId,
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void UpdateDetails(string name, InventoryKind kind, string? size, decimal? unitCost, string? notes, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre del artículo es obligatorio.", nameof(name));
        }

        if (unitCost is < 0)
        {
            throw new ArgumentException("El costo unitario no puede ser negativo.", nameof(unitCost));
        }

        Name = name.Trim();
        Kind = kind;
        Size = Clean(size);
        UnitCost = unitCost;
        Notes = Clean(notes);
        Touch(now);
    }

    /// <summary>Entrada de stock (compra o donación).</summary>
    public void AddStock(int quantity, DateTimeOffset now)
    {
        if (quantity <= 0)
        {
            throw new ArgumentException("La cantidad a ingresar debe ser mayor que cero.", nameof(quantity));
        }

        QuantityTotal += quantity;
        QuantityAvailable += quantity;
        Touch(now);
    }

    /// <summary>Salida de stock (entrega a una jugadora). No permite dejar el stock en negativo.</summary>
    public void RemoveStock(int quantity, DateTimeOffset now)
    {
        if (quantity <= 0)
        {
            throw new ArgumentException("La cantidad a entregar debe ser mayor que cero.", nameof(quantity));
        }

        if (quantity > QuantityAvailable)
        {
            throw new InvalidOperationException($"No hay stock suficiente: quedan {QuantityAvailable} disponibles.");
        }

        QuantityAvailable -= quantity;
        Touch(now);
    }

    /// <summary>Devolución: vuelve al stock disponible (y al total si hacía falta).</summary>
    public void ReturnStock(int quantity, DateTimeOffset now)
    {
        if (quantity <= 0)
        {
            throw new ArgumentException("La cantidad a devolver debe ser mayor que cero.", nameof(quantity));
        }

        QuantityAvailable += quantity;
        if (QuantityAvailable > QuantityTotal)
        {
            QuantityTotal = QuantityAvailable;
        }

        Touch(now);
    }

    public void Deactivate(DateTimeOffset now)
    {
        if (!IsActive)
        {
            return;
        }

        IsActive = false;
        Touch(now);
    }

    private void Touch(DateTimeOffset now)
    {
        UpdatedAt = now;
        Version++;
    }

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}

/// <summary>Movimiento de inventario (entrada, entrega a jugadora o devolución). Se conserva como historial.</summary>
public sealed class InventoryMovement
{
    public Guid Id { get; private set; }
    public Guid AcademyId { get; private set; }
    public Guid ItemId { get; private set; }
    public Guid? PlayerId { get; private set; }
    public Guid? FeeId { get; private set; }
    public InventoryMovementType Type { get; private set; }
    public int Quantity { get; private set; }
    public string? Note { get; private set; }
    public Guid RecordedByUserId { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }

    private InventoryMovement()
    {
    }

    public static InventoryMovement Create(
        Guid academyId,
        Guid itemId,
        InventoryMovementType type,
        int quantity,
        Guid? playerId,
        Guid? feeId,
        string? note,
        Guid recordedByUserId,
        DateTimeOffset now)
    {
        if (quantity <= 0)
        {
            throw new ArgumentException("La cantidad del movimiento debe ser mayor que cero.", nameof(quantity));
        }

        return new InventoryMovement
        {
            Id = Guid.CreateVersion7(now),
            AcademyId = academyId,
            ItemId = itemId,
            PlayerId = playerId,
            FeeId = feeId,
            Type = type,
            Quantity = quantity,
            Note = string.IsNullOrWhiteSpace(note) ? null : note.Trim(),
            RecordedByUserId = recordedByUserId,
            CreatedAt = now
        };
    }
}
