using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using VoleyApp.Api.Http;
using VoleyApp.Api.Services;
using VoleyApp.Application.Abstractions;
using VoleyApp.Domain;
using VoleyApp.Infrastructure.Persistence;

namespace VoleyApp.Api.Endpoints;

public sealed record InventoryItemDto(Guid Id, Guid TeamId, string Name, string Kind, string? Size, int QuantityTotal, int QuantityAvailable, decimal? UnitCost, string? Notes, bool IsActive);
public sealed record InventoryMovementDto(Guid Id, Guid ItemId, string ItemName, Guid? PlayerId, string? PlayerName, Guid? FeeId, string? FeeName, string Type, int Quantity, string? Note, DateTimeOffset CreatedAt);
public sealed record TeamInventoryDto(InventoryItemDto[] Items, InventoryMovementDto[] Movements);
public sealed record CreateInventoryItemRequest(string Name, string Kind, string? Size, int Quantity, decimal? UnitCost, string? Notes);
public sealed record UpdateInventoryItemRequest(string Name, string Kind, string? Size, decimal? UnitCost, string? Notes);
public sealed record CreateInventoryMovementRequest(string Type, int Quantity, Guid? PlayerId, Guid? FeeId, string? Note);
public sealed record InventoryMovementResultDto(InventoryItemDto Item, InventoryMovementDto Movement);

/// <summary>Inventario del equipo: uniformes por talla, balones y equipo. Entregas a jugadoras (opcionalmente ligadas a una cuota), devoluciones y stock.</summary>
public static class InventoryEndpoints
{
    public static void MapInventoryEndpoints(this IEndpointRouteBuilder app)
    {
        var team = app.MapGroup("/api/v1/teams/{teamId:guid}/inventory").WithTags("Inventory").RequireAuthorization();
        team.MapGet("", ListTeamInventory);
        team.MapPost("", CreateItem);

        var items = app.MapGroup("/api/v1/inventory").WithTags("Inventory").RequireAuthorization();
        items.MapPatch("/{id:guid}", UpdateItem);
        items.MapDelete("/{id:guid}", DeactivateItem);
        items.MapPost("/{id:guid}/movements", CreateMovement);
        items.MapGet("/{id:guid}/movements", ListItemMovements);
    }

    private static InventoryItemDto ToDto(InventoryItem i) => new(
        i.Id, i.TeamId, i.Name, i.Kind.ToString(), i.Size, i.QuantityTotal, i.QuantityAvailable, i.UnitCost, i.Notes, i.IsActive);

    private static bool TryParseKind(string? value, out InventoryKind kind) =>
        Enum.TryParse(value, ignoreCase: true, out kind) && Enum.IsDefined(kind);

    private static async Task RequireStaffAsync(VoleyDbContext db, AcademyContext ac, Guid teamId, CancellationToken ct)
    {
        if (!await db.Teams.AnyAsync(t => t.Id == teamId, ct))
        {
            throw new ApiException(404, "Equipo no encontrado.");
        }

        if (!await ac.IsStaffOfTeamAsync(teamId, ct))
        {
            throw new ApiException(403, "No tienes permisos sobre este equipo.");
        }
    }

    private static async Task<List<InventoryMovementDto>> BuildMovementsAsync(VoleyDbContext db, List<InventoryMovement> movements, CancellationToken ct)
    {
        var itemIds = movements.Select(m => m.ItemId).Distinct().ToList();
        var itemNames = await db.InventoryItems.AsNoTracking().Where(i => itemIds.Contains(i.Id)).ToDictionaryAsync(i => i.Id, i => i.Name, ct);
        var playerIds = movements.Where(m => m.PlayerId != null).Select(m => m.PlayerId!.Value).Distinct().ToList();
        var playerNames = await db.Players.AsNoTracking().Where(p => playerIds.Contains(p.Id)).ToDictionaryAsync(p => p.Id, p => p.FullName, ct);
        var feeIds = movements.Where(m => m.FeeId != null).Select(m => m.FeeId!.Value).Distinct().ToList();
        var feeNames = await db.Fees.AsNoTracking().Where(f => feeIds.Contains(f.Id)).ToDictionaryAsync(f => f.Id, f => f.Name, ct);

        return movements.Select(m => new InventoryMovementDto(
            m.Id, m.ItemId, itemNames.TryGetValue(m.ItemId, out var itemName) ? itemName : string.Empty,
            m.PlayerId, m.PlayerId != null && playerNames.TryGetValue(m.PlayerId.Value, out var pn) ? pn : null,
            m.FeeId, m.FeeId != null && feeNames.TryGetValue(m.FeeId.Value, out var fn) ? fn : null,
            m.Type.ToString(), m.Quantity, m.Note, m.CreatedAt)).ToList();
    }

    private static async Task<IResult> ListTeamInventory(
        Guid teamId,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireStaffAsync(db, ac, teamId, ct);

        var items = await db.InventoryItems.AsNoTracking()
            .Where(i => i.TeamId == teamId && i.IsActive)
            .OrderBy(i => i.Kind).ThenBy(i => i.Name)
            .ToListAsync(ct);
        var itemIds = items.Select(i => i.Id).ToList();
        var movements = await db.InventoryMovements.AsNoTracking()
            .Where(m => itemIds.Contains(m.ItemId))
            .OrderByDescending(m => m.CreatedAt)
            .Take(60)
            .ToListAsync(ct);

        return Results.Ok(new TeamInventoryDto(items.Select(ToDto).ToArray(), (await BuildMovementsAsync(db, movements, ct)).ToArray()));
    }

    private static async Task<IResult> CreateItem(
        Guid teamId,
        CreateInventoryItemRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        await RequireStaffAsync(db, ac, teamId, ct);
        if (!TryParseKind(req.Kind, out var kind))
        {
            throw new ApiException(400, "Tipo de artículo inválido. Use Uniform, Ball, Equipment u Other.");
        }

        var now = clock.UtcNow;
        InventoryItem item;
        try
        {
            item = InventoryItem.Create(ac.AcademyId, teamId, req.Name, kind, req.Size, req.Quantity, req.UnitCost, req.Notes, ac.UserId, now);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del artículo inválidos.", ex.Message);
        }

        await using var tx = await db.Database.BeginTransactionAsync(ct);
        db.InventoryItems.Add(item);
        if (item.QuantityTotal > 0)
        {
            db.InventoryMovements.Add(InventoryMovement.Create(ac.AcademyId, item.Id, InventoryMovementType.In, item.QuantityTotal, null, null, "Stock inicial", ac.UserId, now));
        }

        await db.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);
        return Results.Created($"/api/v1/inventory/{item.Id}", ToDto(item));
    }

    private static async Task<IResult> UpdateItem(
        Guid id,
        UpdateInventoryItemRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var item = await db.InventoryItems.FirstOrDefaultAsync(i => i.Id == id && i.IsActive, ct)
            ?? throw new ApiException(404, "Artículo no encontrado.");
        await RequireStaffAsync(db, ac, item.TeamId, ct);
        if (!TryParseKind(req.Kind, out var kind))
        {
            throw new ApiException(400, "Tipo de artículo inválido. Use Uniform, Ball, Equipment u Other.");
        }

        try
        {
            item.UpdateDetails(req.Name, kind, req.Size, req.UnitCost, req.Notes, clock.UtcNow);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, "Datos del artículo inválidos.", ex.Message);
        }

        await db.SaveChangesAsync(ct);
        return Results.Ok(ToDto(item));
    }

    private static async Task<IResult> DeactivateItem(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var item = await db.InventoryItems.FirstOrDefaultAsync(i => i.Id == id && i.IsActive, ct)
            ?? throw new ApiException(404, "Artículo no encontrado.");
        await RequireStaffAsync(db, ac, item.TeamId, ct);
        item.Deactivate(clock.UtcNow);
        await db.SaveChangesAsync(ct);
        return Results.NoContent();
    }

    private static async Task<IResult> CreateMovement(
        Guid id,
        CreateInventoryMovementRequest req,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac,
        IAuditService audit, IDateTimeProvider clock, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var item = await db.InventoryItems.FirstOrDefaultAsync(i => i.Id == id && i.IsActive, ct)
            ?? throw new ApiException(404, "Artículo no encontrado.");
        await RequireStaffAsync(db, ac, item.TeamId, ct);

        if (!Enum.TryParse<InventoryMovementType>(req.Type, ignoreCase: true, out var type) || !Enum.IsDefined(type))
        {
            throw new ApiException(400, "Tipo de movimiento inválido. Use In, Out o Return.");
        }

        if (req.Quantity <= 0)
        {
            throw new ApiException(400, "La cantidad debe ser mayor que cero.");
        }

        Guid? playerId = null;
        if (type == InventoryMovementType.Out)
        {
            if (req.PlayerId is null)
            {
                throw new ApiException(400, "La entrega requiere indicar la jugadora (playerId).");
            }

            var inTeam = await db.TeamPlayers.AnyAsync(tp => tp.PlayerId == req.PlayerId && tp.TeamId == item.TeamId && tp.LeftOn == null, ct);
            if (!inTeam)
            {
                throw new ApiException(400, "La jugadora no pertenece al equipo del artículo.");
            }

            playerId = req.PlayerId;
        }
        else if (req.PlayerId is not null)
        {
            var exists = await db.Players.AnyAsync(p => p.Id == req.PlayerId, ct);
            playerId = exists ? req.PlayerId : null;
        }

        Guid? feeId = null;
        if (req.FeeId is not null)
        {
            var fee = await db.Fees.AsNoTracking().FirstOrDefaultAsync(f => f.Id == req.FeeId && f.DeletedAt == null, ct)
                ?? throw new ApiException(400, "La cuota indicada no existe.");
            if (fee.TeamId is not null && fee.TeamId != item.TeamId)
            {
                throw new ApiException(400, "La cuota no corresponde al equipo del artículo.");
            }

            feeId = fee.Id;
        }

        var now = clock.UtcNow;
        try
        {
            switch (type)
            {
                case InventoryMovementType.In:
                    item.AddStock(req.Quantity, now);
                    break;
                case InventoryMovementType.Out:
                    item.RemoveStock(req.Quantity, now);
                    break;
                case InventoryMovementType.Return:
                    item.ReturnStock(req.Quantity, now);
                    break;
            }
        }
        catch (InvalidOperationException ex)
        {
            throw new ApiException(409, ex.Message);
        }
        catch (ArgumentException ex)
        {
            throw new ApiException(400, ex.Message);
        }

        var movement = InventoryMovement.Create(ac.AcademyId, item.Id, type, req.Quantity, playerId, feeId, req.Note, ac.UserId, now);
        db.InventoryMovements.Add(movement);
        await audit.LogAsync(
            ac.AcademyId, ac.UserId, ac.MembershipId, "inventory.movement", "inventory_item", item.Id.ToString(),
            after: new { item.Name, Type = type.ToString(), req.Quantity, playerId, feeId, Available = item.QuantityAvailable },
            ip: http.ClientIp(), userAgent: http.UserAgent(), cancellationToken: ct);
        await db.SaveChangesAsync(ct);

        var dto = (await BuildMovementsAsync(db, [movement], ct)).Single();
        return Results.Ok(new InventoryMovementResultDto(ToDto(item), dto));
    }

    private static async Task<IResult> ListItemMovements(
        Guid id,
        ClaimsPrincipal principal, HttpContext http, VoleyDbContext db, AcademyContext ac, CancellationToken ct)
    {
        await ac.LoadFromRequestAsync(principal.UserId(), http, ct);
        var item = await db.InventoryItems.AsNoTracking().FirstOrDefaultAsync(i => i.Id == id, ct)
            ?? throw new ApiException(404, "Artículo no encontrado.");
        await RequireStaffAsync(db, ac, item.TeamId, ct);
        var movements = await db.InventoryMovements.AsNoTracking()
            .Where(m => m.ItemId == id)
            .OrderByDescending(m => m.CreatedAt)
            .Take(60)
            .ToListAsync(ct);
        return Results.Ok(await BuildMovementsAsync(db, movements, ct));
    }
}
