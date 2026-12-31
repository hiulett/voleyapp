namespace VoleyApp.Domain;

/// <summary>Identidad global (puede pertenecer a varias academias mediante <see cref="AcademyMembership"/>).</summary>
public sealed class User
{
    public Guid Id { get; private set; }
    public string Email { get; private set; } = string.Empty;
    public string FullName { get; private set; } = string.Empty;
    public string PasswordHash { get; private set; } = string.Empty;
    public bool IsPlatformAdmin { get; private set; }
    public bool IsActive { get; private set; }
    public DateTimeOffset? EmailVerifiedAt { get; private set; }
    public DateTimeOffset CreatedAt { get; private set; }
    public DateTimeOffset UpdatedAt { get; private set; }

    private User()
    {
    }

    public static User Create(
        string email,
        string fullName,
        string passwordHash,
        DateTimeOffset now,
        bool isPlatformAdmin = false,
        Guid? id = null)
    {
        if (string.IsNullOrWhiteSpace(email) || !email.Contains('@'))
        {
            throw new ArgumentException("El correo electrónico no es válido.", nameof(email));
        }

        if (string.IsNullOrWhiteSpace(fullName))
        {
            throw new ArgumentException("El nombre completo es obligatorio.", nameof(fullName));
        }

        if (string.IsNullOrWhiteSpace(passwordHash))
        {
            throw new ArgumentException("El hash de contraseña es obligatorio.", nameof(passwordHash));
        }

        return new User
        {
            Id = id ?? Guid.CreateVersion7(now),
            Email = NormalizeEmail(email),
            FullName = fullName.Trim(),
            PasswordHash = passwordHash,
            IsPlatformAdmin = isPlatformAdmin,
            IsActive = true,
            CreatedAt = now,
            UpdatedAt = now
        };
    }

    public void SetPasswordHash(string passwordHash, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(passwordHash))
        {
            throw new ArgumentException("El hash de contraseña es obligatorio.", nameof(passwordHash));
        }

        PasswordHash = passwordHash;
        UpdatedAt = now;
    }

    public void Rename(string fullName, DateTimeOffset now)
    {
        if (string.IsNullOrWhiteSpace(fullName))
        {
            throw new ArgumentException("El nombre completo es obligatorio.", nameof(fullName));
        }

        FullName = fullName.Trim();
        UpdatedAt = now;
    }

    public void GrantPlatformAdmin(DateTimeOffset now)
    {
        IsPlatformAdmin = true;
        UpdatedAt = now;
    }

    public static string NormalizeEmail(string email) => email.Trim().ToLowerInvariant();
}
