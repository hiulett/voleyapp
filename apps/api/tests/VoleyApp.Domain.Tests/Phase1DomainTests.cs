using VoleyApp.Domain;

namespace VoleyApp.Domain.Tests;

public sealed class UserTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Create_normaliza_el_correo_y_marca_la_cuenta_activa()
    {
        var user = User.Create("  Maria@Example.COM ", "María Pérez", "hash", Now);

        Assert.Equal("maria@example.com", user.Email);
        Assert.True(user.IsActive);
        Assert.False(user.IsPlatformAdmin);
        Assert.Equal(7, user.Id.Version);
    }

    [Theory]
    [InlineData("sin-arroba")]
    [InlineData("")]
    public void Create_rechaza_correo_invalido(string email)
    {
        Assert.Throws<ArgumentException>(() => User.Create(email, "Nombre", "hash", Now));
    }
}

public sealed class MembershipTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Create_asigna_roles_sin_duplicados()
    {
        var membership = AcademyMembership.Create(Guid.NewGuid(), Guid.NewGuid(), Now, Role.Coach, Role.Coach, Role.Assistant);

        Assert.Equal(2, membership.Roles.Count);
        Assert.True(membership.HasRole(Role.Coach));
        Assert.True(membership.HasRole(Role.Assistant));
        Assert.Equal(MembershipStatus.Active, membership.Status);
    }

    [Fact]
    public void AddRole_es_idempotente_y_RemoveRole_quita_el_rol()
    {
        var membership = AcademyMembership.Create(Guid.NewGuid(), Guid.NewGuid(), Now, Role.Guardian);

        membership.AddRole(Role.Guardian, Now.AddMinutes(1));
        Assert.Single(membership.Roles);

        membership.AddRole(Role.Player, Now.AddMinutes(2));
        Assert.Equal(2, membership.Roles.Count);

        membership.RemoveRole(Role.Guardian, Now.AddMinutes(3));
        Assert.False(membership.HasRole(Role.Guardian));
    }

    [Fact]
    public void Create_exige_al_menos_un_rol()
    {
        Assert.Throws<ArgumentException>(() => AcademyMembership.Create(Guid.NewGuid(), Guid.NewGuid(), Now));
    }
}

public sealed class PlayerTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Create_inicia_en_PendingConsent()
    {
        var player = Player.Create(Guid.NewGuid(), "Ana Gómez", new DateOnly(2012, 5, 10), new DateOnly(2026, 12, 31), Now);

        Assert.Equal(PlayerStatus.PendingConsent, player.Status);
        Assert.Null(player.Position);
        Assert.Equal(1, player.Version);
    }

    [Fact]
    public void Create_rechaza_fecha_de_nacimiento_futura_o_igual_a_hoy()
    {
        Assert.Throws<ArgumentException>(() =>
            Player.Create(Guid.NewGuid(), "Ana", new DateOnly(2026, 12, 31), new DateOnly(2026, 12, 31), Now));
    }

    [Fact]
    public void Activate_pasa_a_Active_y_no_permite_doble_activacion()
    {
        var player = Player.Create(Guid.NewGuid(), "Ana", new DateOnly(2012, 5, 10), new DateOnly(2026, 12, 31), Now);

        player.Activate(Now.AddMinutes(5));
        Assert.Equal(PlayerStatus.Active, player.Status);
        Assert.Equal(2, player.Version);
        Assert.Throws<InvalidOperationException>(() => player.Activate(Now.AddMinutes(6)));
    }

    [Fact]
    public void Withdraw_cambia_estado_y_registra_fecha()
    {
        var player = Player.Create(Guid.NewGuid(), "Ana", new DateOnly(2012, 5, 10), new DateOnly(2026, 12, 31), Now);

        player.Withdraw(new DateOnly(2027, 1, 15), Now.AddDays(15));
        Assert.Equal(PlayerStatus.Withdrawn, player.Status);
        Assert.Equal(new DateOnly(2027, 1, 15), player.WithdrawnOn);
    }

    [Fact]
    public void LinkUser_vincula_la_cuenta_de_la_jugadora()
    {
        var player = Player.Create(Guid.NewGuid(), "Ana", new DateOnly(2012, 5, 10), new DateOnly(2026, 12, 31), Now);
        var userId = Guid.NewGuid();

        player.LinkUser(userId, Now.AddMinutes(1));
        Assert.Equal(userId, player.UserId);
    }
}

public sealed class OrganizationTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void TeamPlayer_permite_una_sola_baja()
    {
        var membership = TeamPlayer.Join(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), new DateOnly(2026, 1, 10), Now);

        membership.Leave(new DateOnly(2026, 6, 30));
        Assert.Equal(new DateOnly(2026, 6, 30), membership.LeftOn);
        Assert.Throws<InvalidOperationException>(() => membership.Leave(new DateOnly(2026, 7, 1)));
    }

    [Fact]
    public void TeamStaff_Remove_es_idempotente()
    {
        var staff = TeamStaff.Assign(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), StaffRole.Coach, Now);
        staff.Remove(Now.AddDays(1));
        var removedAt = staff.RemovedAt;
        staff.Remove(Now.AddDays(2));
        Assert.Equal(removedAt, staff.RemovedAt);
    }

    [Fact]
    public void Category_rechaza_nombre_vacio()
    {
        Assert.Throws<ArgumentException>(() => Category.Create(Guid.NewGuid(), "  ", 1, Now));
    }
}

public sealed class InvitationTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);
    private static readonly Guid AcademyId = Guid.NewGuid();
    private static readonly Guid PlayerId = Guid.NewGuid();

    [Fact]
    public void Create_exige_jugadora_para_acudiente_y_jugadora()
    {
        Assert.Throws<ArgumentException>(() => Invitation.Create(AcademyId, "a@b.com", Role.Guardian, "hash", Now.AddDays(7), Now, null));
        Assert.Throws<ArgumentException>(() => Invitation.Create(AcademyId, "a@b.com", Role.Player, "hash", Now.AddDays(7), Now, null));
    }

    [Fact]
    public void Create_normaliza_el_correo()
    {
        var invitation = Invitation.Create(AcademyId, "  Abuela@Example.com ", Role.Guardian, "hash", Now.AddDays(7), Now, null, playerId: PlayerId, relationship: "Abuela");

        Assert.Equal("abuela@example.com", invitation.Email);
        Assert.Equal(InvitationStatus.Pending, invitation.Status);
        Assert.Equal("Abuela", invitation.Relationship);
    }

    [Fact]
    public void Accept_solo_una_vez_y_Revoke_solo_si_esta_pendiente()
    {
        var invitation = Invitation.Create(AcademyId, "a@b.com", Role.Coach, "hash", Now.AddDays(7), Now, null);
        invitation.Accept(Now.AddDays(1));
        Assert.Equal(InvitationStatus.Accepted, invitation.Status);
        Assert.Equal(Now.AddDays(1), invitation.AcceptedAt);
        Assert.Throws<InvalidOperationException>(() => invitation.Accept(Now.AddDays(2)));

        var revoked = Invitation.Create(AcademyId, "c@d.com", Role.Coach, "hash2", Now.AddDays(7), Now, null);
        revoked.Revoke();
        revoked.Revoke();
        Assert.Equal(InvitationStatus.Revoked, revoked.Status);
    }

    [Fact]
    public void IsExpired_compara_la_fecha_de_expiracion()
    {
        var invitation = Invitation.Create(AcademyId, "a@b.com", Role.Coach, "hash", Now.AddDays(7), Now, null);
        Assert.False(invitation.IsExpired(Now.AddDays(6)));
        Assert.True(invitation.IsExpired(Now.AddDays(7)));
    }
}

public sealed class ConsentTests
{
    private static readonly DateTimeOffset Now = new(2026, 12, 31, 15, 0, 0, TimeSpan.Zero);

    [Fact]
    public void Grant_exige_version_y_hash()
    {
        Assert.Throws<ArgumentException>(() => Consent.Grant(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), ConsentType.DataProcessing, "", "hash", null, Now));
        Assert.Throws<ArgumentException>(() => Consent.Grant(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), ConsentType.DataProcessing, "v1", " ", null, Now));
    }

    [Fact]
    public void Revoke_solo_una_vez()
    {
        var consent = Consent.Grant(Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), ConsentType.DataProcessing, "v1", "hash", null, Now);
        consent.Revoke(Now.AddDays(1));
        Assert.Equal(Now.AddDays(1), consent.RevokedAt);
        Assert.Throws<InvalidOperationException>(() => consent.Revoke(Now.AddDays(2)));
    }
}
