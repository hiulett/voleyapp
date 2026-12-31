namespace VoleyApp.Application.Abstractions;

/// <summary>
/// Academia activa de la solicitud. Su valor se fija en el servidor a partir de la membresía
/// verificada del usuario y se publica en PostgreSQL como <c>app.academy_id</c> para las políticas RLS.
/// </summary>
public interface ITenantContext
{
    Guid? AcademyId { get; }

    void SetAcademy(Guid academyId);

    void Clear();
}

public sealed class TenantContext : ITenantContext
{
    public Guid? AcademyId { get; private set; }

    public void SetAcademy(Guid academyId) => AcademyId = academyId;

    public void Clear() => AcademyId = null;
}
