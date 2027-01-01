using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace VoleyApp.Infrastructure.Persistence.Migrations
{
    /// <summary>
    /// Fase 7: planes de entrenamiento reutilizables (plantillas por actividad), biblioteca con duración en
    /// segundos/descanso/series, ejecución del plan de sesión con temporizador y horario semanal con plan sugerido.
    /// Conserva los datos existentes: los minutos pasan a segundos (minutos × 60).
    /// </summary>
    public partial class Phase7PlanesHorario : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // ---- session_plan_items: ejecución (temporizador) ----
            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "completed_at",
                table: "session_plan_items",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "duration_seconds",
                table: "session_plan_items",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<int>(
                name: "elapsed_seconds",
                table: "session_plan_items",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "rest_seconds",
                table: "session_plan_items",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<int>(
                name: "sets",
                table: "session_plan_items",
                type: "integer",
                nullable: false,
                defaultValue: 1);

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "started_at",
                table: "session_plan_items",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "status",
                table: "session_plan_items",
                type: "character varying(20)",
                maxLength: 20,
                nullable: false,
                defaultValue: "Pending");

            // ---- drills: duración en segundos, descanso, series y repeticiones ----
            migrationBuilder.AddColumn<int>(
                name: "duration_seconds",
                table: "drills",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<string>(
                name: "repetitions",
                table: "drills",
                type: "character varying(80)",
                maxLength: 80,
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "rest_seconds",
                table: "drills",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<int>(
                name: "sets",
                table: "drills",
                type: "integer",
                nullable: false,
                defaultValue: 1);

            // ---- events: plan sugerido para la franja del horario ----
            migrationBuilder.AddColumn<Guid>(
                name: "plan_id",
                table: "events",
                type: "uuid",
                nullable: true);

            // ---- migración de datos: minutos → segundos ----
            migrationBuilder.Sql("UPDATE session_plan_items SET duration_seconds = GREATEST(duration_minutes * 60, 1), sets = 1, status = 'Pending';");
            migrationBuilder.Sql("UPDATE drills SET duration_seconds = GREATEST(duration_minutes * 60, 1), sets = 1;");

            migrationBuilder.DropColumn(
                name: "duration_minutes",
                table: "session_plan_items");

            migrationBuilder.DropColumn(
                name: "duration_minutes",
                table: "drills");

            // ---- plantillas de plan ----
            migrationBuilder.CreateTable(
                name: "training_plans",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: true),
                    name = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: false),
                    activity = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    description = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    target_minutes = table.Column<int>(type: "integer", nullable: true),
                    challenge_definition_id = table.Column<Guid>(type: "uuid", nullable: true),
                    is_active = table.Column<bool>(type: "boolean", nullable: false),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_training_plans", x => x.id);
                    table.ForeignKey(
                        name: "fk_training_plans_challenge_definitions_challenge_definition_id",
                        column: x => x.challenge_definition_id,
                        principalTable: "challenge_definitions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "fk_training_plans_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "training_plan_items",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    plan_id = table.Column<Guid>(type: "uuid", nullable: false),
                    drill_id = table.Column<Guid>(type: "uuid", nullable: true),
                    name = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: false),
                    description = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    duration_seconds = table.Column<int>(type: "integer", nullable: false),
                    rest_seconds = table.Column<int>(type: "integer", nullable: false),
                    sets = table.Column<int>(type: "integer", nullable: false),
                    sort_order = table.Column<int>(type: "integer", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_training_plan_items", x => x.id);
                    table.CheckConstraint("ck_training_plan_items_duration", "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");
                    table.ForeignKey(
                        name: "fk_training_plan_items_drills_drill_id",
                        column: x => x.drill_id,
                        principalTable: "drills",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "fk_training_plan_items_training_plans_plan_id",
                        column: x => x.plan_id,
                        principalTable: "training_plans",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.AddCheckConstraint(
                name: "ck_session_plan_items_duration",
                table: "session_plan_items",
                sql: "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");

            migrationBuilder.AddCheckConstraint(
                name: "ck_drills_duration",
                table: "drills",
                sql: "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");

            migrationBuilder.CreateIndex(
                name: "ix_training_plan_items_drill_id",
                table: "training_plan_items",
                column: "drill_id");

            migrationBuilder.CreateIndex(
                name: "ix_training_plan_items_plan_id_sort_order",
                table: "training_plan_items",
                columns: new[] { "plan_id", "sort_order" });

            migrationBuilder.CreateIndex(
                name: "ix_training_plans_academy_id_is_active",
                table: "training_plans",
                columns: new[] { "academy_id", "is_active" });

            migrationBuilder.CreateIndex(
                name: "ix_training_plans_challenge_definition_id",
                table: "training_plans",
                column: "challenge_definition_id");

            migrationBuilder.CreateIndex(
                name: "ix_training_plans_team_id_activity",
                table: "training_plans",
                columns: new[] { "team_id", "activity" });

            // RLS por academia en las tablas nuevas.
            migrationBuilder.Sql(
                """
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY['training_plans','training_plan_items']
                  LOOP
                    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
                    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
                    EXECUTE format(
                      'CREATE POLICY tenant_isolation ON public.%I USING (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid) WITH CHECK (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid)',
                      t);
                  END LOOP;
                END $$;
                """);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql("DROP POLICY IF EXISTS tenant_isolation ON public.training_plan_items;");
            migrationBuilder.Sql("DROP POLICY IF EXISTS tenant_isolation ON public.training_plans;");

            migrationBuilder.DropTable(
                name: "training_plan_items");

            migrationBuilder.DropTable(
                name: "training_plans");

            migrationBuilder.DropCheckConstraint(
                name: "ck_session_plan_items_duration",
                table: "session_plan_items");

            migrationBuilder.DropCheckConstraint(
                name: "ck_drills_duration",
                table: "drills");

            migrationBuilder.AddColumn<int>(
                name: "duration_minutes",
                table: "session_plan_items",
                type: "integer",
                nullable: false,
                defaultValue: 1);

            migrationBuilder.AddColumn<int>(
                name: "duration_minutes",
                table: "drills",
                type: "integer",
                nullable: false,
                defaultValue: 1);

            migrationBuilder.Sql("UPDATE session_plan_items SET duration_minutes = GREATEST(duration_seconds / 60, 1);");
            migrationBuilder.Sql("UPDATE drills SET duration_minutes = GREATEST(duration_seconds / 60, 1);");

            migrationBuilder.DropColumn(name: "completed_at", table: "session_plan_items");
            migrationBuilder.DropColumn(name: "duration_seconds", table: "session_plan_items");
            migrationBuilder.DropColumn(name: "elapsed_seconds", table: "session_plan_items");
            migrationBuilder.DropColumn(name: "rest_seconds", table: "session_plan_items");
            migrationBuilder.DropColumn(name: "sets", table: "session_plan_items");
            migrationBuilder.DropColumn(name: "started_at", table: "session_plan_items");
            migrationBuilder.DropColumn(name: "status", table: "session_plan_items");
            migrationBuilder.DropColumn(name: "plan_id", table: "events");
            migrationBuilder.DropColumn(name: "duration_seconds", table: "drills");
            migrationBuilder.DropColumn(name: "repetitions", table: "drills");
            migrationBuilder.DropColumn(name: "rest_seconds", table: "drills");
            migrationBuilder.DropColumn(name: "sets", table: "drills");
        }
    }
}
