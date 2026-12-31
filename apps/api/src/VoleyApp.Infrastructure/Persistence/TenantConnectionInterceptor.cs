using System.Data.Common;
using Microsoft.EntityFrameworkCore.Diagnostics;
using VoleyApp.Application.Abstractions;

namespace VoleyApp.Infrastructure.Persistence;

/// <summary>
/// Publica la academia activa de la solicitud en la sesión de PostgreSQL (<c>app.academy_id</c>)
/// cada vez que se abre una conexión, para que las políticas RLS filtren por academia.
/// Si no hay academia en contexto se publica una cadena vacía: las políticas fallan cerradas.
/// </summary>
public sealed class TenantConnectionInterceptor(ITenantContext tenant) : DbConnectionInterceptor
{
    private const string Sql = "SELECT set_config('app.academy_id', @academy_id, false)";

    public override void ConnectionOpened(DbConnection connection, ConnectionEndEventData eventData)
    {
        using var command = CreateCommand(connection);
        command.ExecuteNonQuery();
    }

    public override async Task ConnectionOpenedAsync(
        DbConnection connection,
        ConnectionEndEventData eventData,
        CancellationToken cancellationToken = default)
    {
        await using var command = CreateCommand(connection);
        await command.ExecuteNonQueryAsync(cancellationToken);
    }

    private DbCommand CreateCommand(DbConnection connection)
    {
        var command = connection.CreateCommand();
        command.CommandText = Sql;
        var parameter = command.CreateParameter();
        parameter.ParameterName = "academy_id";
        parameter.Value = tenant.AcademyId?.ToString() ?? string.Empty;
        command.Parameters.Add(parameter);
        return command;
    }
}
