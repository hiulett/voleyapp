using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace VoleyApp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Phase3Progreso : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "attitude_entries",
                columns: table => new
                {
                    session_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    score = table.Column<int>(type: "integer", nullable: false),
                    note = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    rated_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_attitude_entries", x => new { x.session_id, x.player_id });
                    table.CheckConstraint("ck_attitude_entries_score", "score BETWEEN 1 AND 5");
                    table.ForeignKey(
                        name: "fk_attitude_entries_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_attitude_entries_sessions_session_id",
                        column: x => x.session_id,
                        principalTable: "sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "badge_definitions",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: true),
                    code = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    name = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: false),
                    description = table.Column<string>(type: "character varying(400)", maxLength: 400, nullable: false),
                    icon = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    rule_type = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    rule_json = table.Column<string>(type: "jsonb", nullable: false),
                    is_active = table.Column<bool>(type: "boolean", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_badge_definitions", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "notifications",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    type = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    title = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: false),
                    body = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: false),
                    data_json = table.Column<string>(type: "jsonb", nullable: true),
                    dedupe_key = table.Column<string>(type: "character varying(160)", maxLength: 160, nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    read_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_notifications", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "player_goals",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    metric_code = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    physical_test_definition_id = table.Column<Guid>(type: "uuid", nullable: true),
                    baseline_value = table.Column<decimal>(type: "numeric(12,4)", nullable: false),
                    target_value = table.Column<decimal>(type: "numeric(12,4)", nullable: false),
                    direction = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    start_date = table.Column<DateOnly>(type: "date", nullable: false),
                    due_date = table.Column<DateOnly>(type: "date", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    achieved_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    notes = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_player_goals", x => x.id);
                    table.ForeignKey(
                        name: "fk_player_goals_physical_test_definitions_physical_test_defini",
                        column: x => x.physical_test_definition_id,
                        principalTable: "physical_test_definitions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_player_goals_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "player_of_week",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: false),
                    week_start = table.Column<DateOnly>(type: "date", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    reason = table.Column<string>(type: "text", nullable: false),
                    selected_by_membership_id = table.Column<Guid>(type: "uuid", nullable: false),
                    suggestion_snapshot_json = table.Column<string>(type: "jsonb", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    published_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_player_of_week", x => x.id);
                    table.ForeignKey(
                        name: "fk_player_of_week_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_player_of_week_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "player_badges",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    badge_definition_id = table.Column<Guid>(type: "uuid", nullable: false),
                    awarded_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    evidence_json = table.Column<string>(type: "jsonb", nullable: true),
                    reason = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: false),
                    awarded_by_user_id = table.Column<Guid>(type: "uuid", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_player_badges", x => x.id);
                    table.ForeignKey(
                        name: "fk_player_badges_badge_definitions_badge_definition_id",
                        column: x => x.badge_definition_id,
                        principalTable: "badge_definitions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_player_badges_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "ix_attitude_entries_academy_id_player_id",
                table: "attitude_entries",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_attitude_entries_player_id",
                table: "attitude_entries",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_badge_definitions_academy_id_code",
                table: "badge_definitions",
                columns: new[] { "academy_id", "code" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_notifications_user_id_created_at",
                table: "notifications",
                columns: new[] { "user_id", "created_at" });

            migrationBuilder.CreateIndex(
                name: "ix_notifications_user_id_dedupe_key",
                table: "notifications",
                columns: new[] { "user_id", "dedupe_key" },
                unique: true,
                filter: "\"dedupe_key\" IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "ix_player_badges_academy_id_player_id",
                table: "player_badges",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_player_badges_badge_definition_id",
                table: "player_badges",
                column: "badge_definition_id");

            migrationBuilder.CreateIndex(
                name: "ix_player_badges_player_id_badge_definition_id",
                table: "player_badges",
                columns: new[] { "player_id", "badge_definition_id" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_player_goals_academy_id_player_id",
                table: "player_goals",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_player_goals_physical_test_definition_id",
                table: "player_goals",
                column: "physical_test_definition_id");

            migrationBuilder.CreateIndex(
                name: "ix_player_goals_player_id",
                table: "player_goals",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_player_of_week_player_id",
                table: "player_of_week",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_player_of_week_team_id_week_start",
                table: "player_of_week",
                columns: new[] { "team_id", "week_start" },
                unique: true);

            ApplyPhase3Security(migrationBuilder);
        }

        /// <summary>RLS de las tablas de progreso, insignias del sistema y bitácora append-only de insignias ganadas.</summary>
        private static void ApplyPhase3Security(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(
                """
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY['player_goals','player_badges','player_of_week','attitude_entries','notifications']
                  LOOP
                    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
                    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
                    EXECUTE format(
                      'CREATE POLICY tenant_isolation ON public.%I USING (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid) WITH CHECK (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid)',
                      t);
                  END LOOP;
                END $$;

                -- Insignias: las del sistema (academy_id NULL) son visibles para todas las academias;
                -- las escrituras de la aplicación solo pueden crear filas de la academia activa.
                ALTER TABLE public.badge_definitions ENABLE ROW LEVEL SECURITY;
                ALTER TABLE public.badge_definitions FORCE ROW LEVEL SECURITY;
                CREATE POLICY tenant_isolation ON public.badge_definitions
                  USING (academy_id IS NULL OR academy_id = nullif(current_setting('app.academy_id', true), '')::uuid)
                  WITH CHECK (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid);

                -- Las insignias ganadas no se pierden: append-only.
                CREATE TRIGGER player_badges_no_update_delete
                  BEFORE UPDATE OR DELETE ON public.player_badges
                  FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

                -- Insignias del sistema configurables por las academias (se pueden desactivar/crear otras propias).
                INSERT INTO public.badge_definitions (id, academy_id, code, name, description, icon, rule_type, rule_json, is_active, created_at) VALUES
                  ('01900000-0000-7000-8000-0000000000b1', NULL, 'streak_10_serves_no_error', '10 saques seguidos sin error', 'Completa una racha de 10 saques consecutivos sin error (calificación 1 o más).', 'serve', 'Streak', '{"fundamental":"Serve","minRating":1,"count":10}'::jsonb, true, now()),
                  ('01900000-0000-7000-8000-0000000000b2', NULL, 'month_full_attendance', 'Mes de asistencia completa', 'Asistencia del 100 % durante 30 días con al menos 4 convocatorias.', 'calendar', 'Attendance', '{"minPct":100,"minSessions":4,"windowDays":30}'::jsonb, true, now()),
                  ('01900000-0000-7000-8000-0000000000b3', NULL, 'reception_improvement', 'Mejora en recepción', 'Mejora el promedio de recepción en al menos 0.3 puntos respecto a los 30 días anteriores.', 'reception', 'Improvement', '{"metric":"reception_avg","delta":0.3,"windowDays":30,"minAttempts":3}'::jsonb, true, now())
                ON CONFLICT DO NOTHING;
                """);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "attitude_entries");

            migrationBuilder.DropTable(
                name: "notifications");

            migrationBuilder.DropTable(
                name: "player_badges");

            migrationBuilder.DropTable(
                name: "player_goals");

            migrationBuilder.DropTable(
                name: "player_of_week");

            migrationBuilder.DropTable(
                name: "badge_definitions");
        }
    }
}
