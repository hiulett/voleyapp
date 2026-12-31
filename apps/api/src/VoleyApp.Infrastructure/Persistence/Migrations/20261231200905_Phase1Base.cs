using System;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

namespace VoleyApp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Phase1Base : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "academy_memberships",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_academy_memberships", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "audit_log",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: true),
                    actor_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    actor_membership_id = table.Column<Guid>(type: "uuid", nullable: true),
                    action = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    entity_type = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    entity_id = table.Column<string>(type: "character varying(64)", maxLength: 64, nullable: true),
                    before_json = table.Column<string>(type: "jsonb", nullable: true),
                    after_json = table.Column<string>(type: "jsonb", nullable: true),
                    ip = table.Column<string>(type: "character varying(64)", maxLength: 64, nullable: true),
                    user_agent = table.Column<string>(type: "character varying(400)", maxLength: 400, nullable: true),
                    occurred_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_audit_log", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "categories",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    name = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    sort_order = table.Column<int>(type: "integer", nullable: false),
                    is_active = table.Column<bool>(type: "boolean", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_categories", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "data_subject_requests",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    requested_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    type = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    description = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: false),
                    resolution_notes = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    resolved_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_data_subject_requests", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "invitations",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    email = table.Column<string>(type: "character varying(254)", maxLength: 254, nullable: false),
                    role = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: true),
                    team_id = table.Column<Guid>(type: "uuid", nullable: true),
                    relationship = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: true),
                    token_hash = table.Column<string>(type: "character varying(64)", maxLength: 64, nullable: false),
                    expires_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    accepted_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    invited_by_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_invitations", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "refresh_tokens",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    device_id = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    token_hash = table.Column<string>(type: "character varying(64)", maxLength: 64, nullable: false),
                    expires_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    revoked_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    replaced_by_token_id = table.Column<Guid>(type: "uuid", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_refresh_tokens", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "sensitive_access_log",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    actor_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    entity_type = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    entity_id = table.Column<string>(type: "character varying(64)", maxLength: 64, nullable: false),
                    context = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    occurred_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_sensitive_access_log", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "users",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    email = table.Column<string>(type: "character varying(254)", maxLength: 254, nullable: false),
                    full_name = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: false),
                    password_hash = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    is_platform_admin = table.Column<bool>(type: "boolean", nullable: false),
                    is_active = table.Column<bool>(type: "boolean", nullable: false),
                    email_verified_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_users", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "membership_roles",
                columns: table => new
                {
                    membership_id = table.Column<Guid>(type: "uuid", nullable: false),
                    role = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_membership_roles", x => new { x.membership_id, x.role });
                    table.ForeignKey(
                        name: "fk_membership_roles_academy_memberships_membership_id",
                        column: x => x.membership_id,
                        principalTable: "academy_memberships",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "teams",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    category_id = table.Column<Guid>(type: "uuid", nullable: false),
                    name = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: false),
                    season_label = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    is_active = table.Column<bool>(type: "boolean", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_teams", x => x.id);
                    table.ForeignKey(
                        name: "fk_teams_categories_category_id",
                        column: x => x.category_id,
                        principalTable: "categories",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "players",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    full_name = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: false),
                    birth_date = table.Column<DateOnly>(type: "date", nullable: false),
                    position = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    jersey_number = table.Column<int>(type: "integer", nullable: true),
                    uniform_size = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    emergency_contact_name = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: true),
                    emergency_contact_phone = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    joined_on = table.Column<DateOnly>(type: "date", nullable: false),
                    withdrawn_on = table.Column<DateOnly>(type: "date", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_players", x => x.id);
                    table.ForeignKey(
                        name: "fk_players_users_user_id",
                        column: x => x.user_id,
                        principalTable: "users",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "team_staff",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: false),
                    membership_id = table.Column<Guid>(type: "uuid", nullable: false),
                    staff_role = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    assigned_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    removed_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_team_staff", x => x.id);
                    table.ForeignKey(
                        name: "fk_team_staff_academy_memberships_membership_id",
                        column: x => x.membership_id,
                        principalTable: "academy_memberships",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_team_staff_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "consents",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    guardian_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    consent_type = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    policy_version = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    text_hash = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    granted_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    revoked_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    evidence_json = table.Column<string>(type: "jsonb", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_consents", x => x.id);
                    table.ForeignKey(
                        name: "fk_consents_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "player_guardians",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    guardian_membership_id = table.Column<Guid>(type: "uuid", nullable: false),
                    relationship = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    is_primary = table.Column<bool>(type: "boolean", nullable: false),
                    linked_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    unlinked_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_player_guardians", x => x.id);
                    table.ForeignKey(
                        name: "fk_player_guardians_academy_memberships_guardian_membership_id",
                        column: x => x.guardian_membership_id,
                        principalTable: "academy_memberships",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_player_guardians_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "player_medical",
                columns: table => new
                {
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    allergies = table.Column<string>(type: "text", nullable: true),
                    injuries = table.Column<string>(type: "text", nullable: true),
                    updated_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_player_medical", x => x.player_id);
                    table.ForeignKey(
                        name: "fk_player_medical_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "team_players",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    joined_on = table.Column<DateOnly>(type: "date", nullable: false),
                    left_on = table.Column<DateOnly>(type: "date", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_team_players", x => x.id);
                    table.ForeignKey(
                        name: "fk_team_players_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_team_players_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "ix_academy_memberships_academy_id_user_id",
                table: "academy_memberships",
                columns: new[] { "academy_id", "user_id" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_audit_log_academy_id_occurred_at",
                table: "audit_log",
                columns: new[] { "academy_id", "occurred_at" });

            migrationBuilder.CreateIndex(
                name: "ix_categories_academy_id_name",
                table: "categories",
                columns: new[] { "academy_id", "name" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_consents_academy_id_player_id",
                table: "consents",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ux_consents_active_per_type",
                table: "consents",
                columns: new[] { "player_id", "consent_type" },
                unique: true,
                filter: "\"revoked_at\" IS NULL");

            migrationBuilder.CreateIndex(
                name: "ix_data_subject_requests_academy_id_status",
                table: "data_subject_requests",
                columns: new[] { "academy_id", "status" });

            migrationBuilder.CreateIndex(
                name: "ix_invitations_academy_id_status",
                table: "invitations",
                columns: new[] { "academy_id", "status" });

            migrationBuilder.CreateIndex(
                name: "ix_invitations_token_hash",
                table: "invitations",
                column: "token_hash",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_membership_roles_academy_id",
                table: "membership_roles",
                column: "academy_id");

            migrationBuilder.CreateIndex(
                name: "ix_player_guardians_academy_id_player_id",
                table: "player_guardians",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_player_guardians_guardian_membership_id",
                table: "player_guardians",
                column: "guardian_membership_id");

            migrationBuilder.CreateIndex(
                name: "ux_player_guardians_active_link",
                table: "player_guardians",
                columns: new[] { "player_id", "guardian_membership_id" },
                unique: true,
                filter: "\"unlinked_at\" IS NULL");

            migrationBuilder.CreateIndex(
                name: "ix_players_academy_id_status",
                table: "players",
                columns: new[] { "academy_id", "status" });

            migrationBuilder.CreateIndex(
                name: "ix_players_user_id",
                table: "players",
                column: "user_id",
                unique: true,
                filter: "\"user_id\" IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "ix_refresh_tokens_token_hash",
                table: "refresh_tokens",
                column: "token_hash",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_refresh_tokens_user_id",
                table: "refresh_tokens",
                column: "user_id");

            migrationBuilder.CreateIndex(
                name: "ix_sensitive_access_log_academy_id_occurred_at",
                table: "sensitive_access_log",
                columns: new[] { "academy_id", "occurred_at" });

            migrationBuilder.CreateIndex(
                name: "ix_team_players_academy_id_team_id",
                table: "team_players",
                columns: new[] { "academy_id", "team_id" });

            migrationBuilder.CreateIndex(
                name: "ix_team_players_team_id",
                table: "team_players",
                column: "team_id");

            migrationBuilder.CreateIndex(
                name: "ux_team_players_active_player",
                table: "team_players",
                column: "player_id",
                unique: true,
                filter: "\"left_on\" IS NULL");

            migrationBuilder.CreateIndex(
                name: "ix_team_staff_academy_id_team_id",
                table: "team_staff",
                columns: new[] { "academy_id", "team_id" });

            migrationBuilder.CreateIndex(
                name: "ix_team_staff_membership_id",
                table: "team_staff",
                column: "membership_id");

            migrationBuilder.CreateIndex(
                name: "ix_team_staff_team_id",
                table: "team_staff",
                column: "team_id");

            migrationBuilder.CreateIndex(
                name: "ix_teams_academy_id",
                table: "teams",
                column: "academy_id");

            migrationBuilder.CreateIndex(
                name: "ix_teams_category_id",
                table: "teams",
                column: "category_id");

            migrationBuilder.CreateIndex(
                name: "ix_users_email",
                table: "users",
                column: "email",
                unique: true);

            ApplyPhase1Security(migrationBuilder);
        }

        /// <summary>RLS por academia, política de invitación por token, trigger de consentimiento y bitácoras append-only.</summary>
        private static void ApplyPhase1Security(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(
                """
                -- RLS por academia (defensa en profundidad; la API además valida membresía y alcance por recurso)
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY[
                    'academy_memberships','membership_roles','categories','teams','team_staff','team_players',
                    'players','player_medical','player_guardians','consents','invitations','data_subject_requests',
                    'audit_log','sensitive_access_log']
                  LOOP
                    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
                    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
                  END LOOP;
                END $$;

                -- Regla estándar: la fila pertenece a la academia publicada en app.academy_id (sin academia no se ve nada)
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY[
                    'categories','teams','team_staff','team_players','players','player_medical',
                    'player_guardians','consents','data_subject_requests','audit_log','sensitive_access_log']
                  LOOP
                    EXECUTE format(
                      'CREATE POLICY tenant_isolation ON public.%I USING (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid) WITH CHECK (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid)',
                      t);
                  END LOOP;
                END $$;

                -- Membresías: se pueden leer las propias (app.user_id) para el inicio de sesión; escribir solo en la academia activa
                CREATE POLICY tenant_isolation ON public.academy_memberships
                  USING (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid
                         OR user_id = nullif(current_setting('app.user_id', true), '')::uuid)
                  WITH CHECK (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid);

                CREATE POLICY tenant_isolation ON public.membership_roles
                  USING (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid
                         OR EXISTS (
                           SELECT 1 FROM public.academy_memberships m
                           WHERE m.id = membership_roles.membership_id
                             AND m.user_id = nullif(current_setting('app.user_id', true), '')::uuid))
                  WITH CHECK (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid);

                -- Invitaciones: además de la academia activa, se puede leer la invitación cuyo hash de token se presenta
                CREATE POLICY tenant_isolation ON public.invitations
                  USING (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid
                         OR token_hash = nullif(current_setting('app.invitation_token_hash', true), ''))
                  WITH CHECK (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid);

                -- Una jugadora solo puede pasar a Active si existe consentimiento DataProcessing activo
                CREATE OR REPLACE FUNCTION public.enforce_player_activation_consent() RETURNS trigger
                LANGUAGE plpgsql AS $$
                BEGIN
                  IF NEW.status = 'Active' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'Active') THEN
                    IF NOT EXISTS (
                      SELECT 1 FROM public.consents c
                      WHERE c.player_id = NEW.id
                        AND c.academy_id = NEW.academy_id
                        AND c.consent_type = 'DataProcessing'
                        AND c.revoked_at IS NULL
                    ) THEN
                      RAISE EXCEPTION 'No se puede activar una jugadora sin consentimiento de tratamiento de datos (DataProcessing)'
                        USING ERRCODE = 'check_violation';
                    END IF;
                  END IF;
                  RETURN NEW;
                END $$;

                CREATE TRIGGER trg_players_activation_consent
                  BEFORE INSERT OR UPDATE OF status ON public.players
                  FOR EACH ROW EXECUTE FUNCTION public.enforce_player_activation_consent();

                -- Bitácoras append-only
                CREATE TRIGGER audit_log_no_update_delete
                  BEFORE UPDATE OR DELETE ON public.audit_log
                  FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

                CREATE TRIGGER sensitive_access_log_no_update_delete
                  BEFORE UPDATE OR DELETE ON public.sensitive_access_log
                  FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();
                """);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "audit_log");

            migrationBuilder.DropTable(
                name: "consents");

            migrationBuilder.DropTable(
                name: "data_subject_requests");

            migrationBuilder.DropTable(
                name: "invitations");

            migrationBuilder.DropTable(
                name: "membership_roles");

            migrationBuilder.DropTable(
                name: "player_guardians");

            migrationBuilder.DropTable(
                name: "player_medical");

            migrationBuilder.DropTable(
                name: "refresh_tokens");

            migrationBuilder.DropTable(
                name: "sensitive_access_log");

            migrationBuilder.DropTable(
                name: "team_players");

            migrationBuilder.DropTable(
                name: "team_staff");

            migrationBuilder.DropTable(
                name: "players");

            migrationBuilder.DropTable(
                name: "academy_memberships");

            migrationBuilder.DropTable(
                name: "teams");

            migrationBuilder.DropTable(
                name: "users");

            migrationBuilder.DropTable(
                name: "categories");

            migrationBuilder.Sql("DROP FUNCTION IF EXISTS public.enforce_player_activation_consent();");
        }
    }
}
