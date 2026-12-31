namespace VoleyApp.Domain;

public enum AcademyStatus
{
    Active,
    Suspended
}

/// <summary>Academia (tenant raíz). Toda tabla de negocio referencia <see cref="Id"/> como academy_id.</summary>
public sealed class Academy
{
    public const string DefaultTimezone = "America/Panama";

    public Guid Id { get; private set; }
    public string Name { get; private set; } = string.Empty;
    public string Slug { get; private set; } = string.Empty;
    public AcademyStatus Status { get; private set; }
    public string Timezone { get; private set; } = DefaultTimezone;
    public string SettingsJson { get; private set; } = "{}";
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }
    public long Version { get; private set; }

    private Academy()
    {
        // EF Core
    }

    public static Academy Create(string name, string slug, DateTimeOffset now, Guid? id = null)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre de la academia es obligatorio.", nameof(name));
        }

        if (string.IsNullOrWhiteSpace(slug))
        {
            throw new ArgumentException("El slug de la academia es obligatorio.", nameof(slug));
        }

        return new Academy
        {
            Id = id ?? Guid.CreateVersion7(now),
            Name = name.Trim(),
            Slug = NormalizeSlug(slug),
            Status = AcademyStatus.Active,
            Timezone = DefaultTimezone,
            SettingsJson = "{}",
            CreatedAt = now,
            UpdatedAt = now,
            Version = 1
        };
    }

    public void Rename(string name, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ArgumentException("El nombre de la academia es obligatorio.", nameof(name));
        }

        Name = name.Trim();
        Touch(now);
    }

    public void Suspend(DateTimeOffset now)
    {
        Status = AcademyStatus.Suspended;
        Touch(now);
    }

    public void Reactivate(DateTimeOffset now)
    {
        Status = AcademyStatus.Active;
        Touch(now);
    }

    public static string NormalizeSlug(string slug) =>
        slug.Trim().ToLowerInvariant().Replace(' ', '-');

    private void Touch(DateTimeOffset now)
    {
        UpdatedAt = now;
        Version++;
    }
}
