using VoleyApp.Domain;

namespace VoleyApp.Domain.Tests;

public sealed class AcademyTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Create_aplica_valores_por_defecto()
    {
        var academy = Academy.Create("Academia Panamá", "Academia Panama", Now);

        Assert.NotEqual(Guid.Empty, academy.Id);
        Assert.Equal("Academia Panamá", academy.Name);
        Assert.Equal("academia-panama", academy.Slug);
        Assert.Equal(AcademyStatus.Active, academy.Status);
        Assert.Equal("America/Panama", academy.Timezone);
        Assert.Equal(Now, academy.CreatedAt);
        Assert.Equal(Now, academy.UpdatedAt);
        Assert.Equal(1, academy.Version);
    }

    [Fact]
    public void Create_genera_identificadores_ordenables_UUIDv7()
    {
        var first = Academy.Create("A", "a", Now);
        var second = Academy.Create("B", "b", Now.AddMilliseconds(1));

        Assert.Equal(7, first.Id.Version);
        Assert.True(first.Id.CompareTo(second.Id) < 0);
        Assert.True(string.CompareOrdinal(first.Id.ToString(), second.Id.ToString()) < 0);
    }

    [Theory]
    [InlineData("", "slug")]
    [InlineData("   ", "slug")]
    [InlineData("Nombre", "")]
    public void Create_rechaza_nombre_o_slug_vacios(string name, string slug)
    {
        Assert.Throws<ArgumentException>(() => Academy.Create(name, slug, Now));
    }

    [Fact]
    public void Suspend_y_Reactivate_cambian_estado_e_incrementan_version()
    {
        var academy = Academy.Create("Academia", "academia", Now);

        academy.Suspend(Now.AddMinutes(5));
        Assert.Equal(AcademyStatus.Suspended, academy.Status);
        Assert.Equal(2, academy.Version);
        Assert.Equal(Now.AddMinutes(5), academy.UpdatedAt);

        academy.Reactivate(Now.AddMinutes(10));
        Assert.Equal(AcademyStatus.Active, academy.Status);
        Assert.Equal(3, academy.Version);
    }
}
