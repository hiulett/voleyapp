using System;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

namespace VoleyApp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Phase8SesionesPartidosRetos : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // ---------- 1) Soltar llaves/Ã­ndices/restricciones viejas que cambian de forma ----------
            migrationBuilder.DropForeignKey(name: "fk_sessions_event_occurrences_occurrence_id", table: "sessions");
            migrationBuilder.DropForeignKey(name: "fk_training_plans_challenge_definitions_challenge_definition_id", table: "training_plans");
            migrationBuilder.DropIndex(name: "ix_training_plans_challenge_definition_id", table: "training_plans");
            migrationBuilder.DropCheckConstraint(name: "ck_training_plan_items_duration", table: "training_plan_items");
            migrationBuilder.DropIndex(name: "ix_sessions_academy_id_team_id_started_at", table: "sessions");
            migrationBuilder.DropIndex(name: "ix_sessions_occurrence_id", table: "sessions");
            migrationBuilder.DropPrimaryKey(name: "pk_session_players", table: "session_players");
            migrationBuilder.DropCheckConstraint(name: "ck_session_plan_items_duration", table: "session_plan_items");
            migrationBuilder.DropPrimaryKey(name: "pk_effort_entries", table: "effort_entries");
            migrationBuilder.DropIndex(name: "ix_attendance_session_id_player_id", table: "attendance");

            // ---------- 2) Columnas nuevas (temporales donde hace falta rellenar datos) ----------
            migrationBuilder.AddColumn<string>(
                name: "kind", table: "training_plan_items", type: "character varying(20)", maxLength: 20,
                nullable: false, defaultValue: "Exercise");
            migrationBuilder.AddColumn<Guid>(
                name: "challenge_definition_id", table: "training_plan_items", type: "uuid", nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "kind", table: "session_plan_items", type: "character varying(20)", maxLength: 20,
                nullable: false, defaultValue: "Exercise");
            migrationBuilder.AddColumn<Guid>(
                name: "challenge_definition_id", table: "session_plan_items", type: "uuid", nullable: true);

            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "scheduled_start", table: "sessions", type: "timestamp with time zone", nullable: false,
                defaultValue: new DateTimeOffset(new DateTime(1, 1, 1, 0, 0, 0, 0, DateTimeKind.Unspecified), new TimeSpan(0, 0, 0, 0)));
            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "scheduled_end", table: "sessions", type: "timestamp with time zone", nullable: false,
                defaultValue: new DateTimeOffset(new DateTime(1, 1, 1, 0, 0, 0, 0, DateTimeKind.Unspecified), new TimeSpan(0, 0, 0, 0)));
            migrationBuilder.AddColumn<Guid>(
                name: "plan_template_id", table: "sessions", type: "uuid", nullable: true);

            migrationBuilder.AlterColumn<DateTimeOffset>(
                name: "started_at", table: "sessions", type: "timestamp with time zone", nullable: true,
                oldClrType: typeof(DateTimeOffset), oldType: "timestamp with time zone");
            migrationBuilder.AlterColumn<string>(
                name: "notes", table: "sessions", type: "character varying(1000)", maxLength: 1000, nullable: true,
                oldClrType: typeof(string), oldType: "text", oldNullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id", table: "session_players", type: "uuid", nullable: true,
                oldClrType: typeof(Guid), oldType: "uuid");
            migrationBuilder.AddColumn<Guid>(
                name: "id", table: "session_players", type: "uuid", nullable: true);
            migrationBuilder.AddColumn<Guid>(
                name: "match_id", table: "session_players", type: "uuid", nullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id", table: "effort_entries", type: "uuid", nullable: true,
                oldClrType: typeof(Guid), oldType: "uuid");
            migrationBuilder.AddColumn<Guid>(
                name: "id", table: "effort_entries", type: "uuid", nullable: true);
            migrationBuilder.AddColumn<Guid>(
                name: "match_id", table: "effort_entries", type: "uuid", nullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id", table: "attendance", type: "uuid", nullable: true,
                oldClrType: typeof(Guid), oldType: "uuid");
            migrationBuilder.AddColumn<Guid>(
                name: "match_id", table: "attendance", type: "uuid", nullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id", table: "action_entries", type: "uuid", nullable: true,
                oldClrType: typeof(Guid), oldType: "uuid");
            migrationBuilder.AddColumn<Guid>(
                name: "match_id", table: "action_entries", type: "uuid", nullable: true);
            migrationBuilder.AddColumn<Guid>(
                name: "session_plan_item_id", table: "action_entries", type: "uuid", nullable: true);

            migrationBuilder.CreateTable(
                name: "matches",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: false),
                    opponent = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: false),
                    location = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    scheduled_start = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    scheduled_end = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    started_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    ended_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    sets_json = table.Column<string>(type: "jsonb", nullable: true),
                    team_score = table.Column<int>(type: "integer", nullable: true),
                    opponent_score = table.Column<int>(type: "integer", nullable: true),
                    notes = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    closed_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    closed_by_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_matches", x => x.id);
                    table.CheckConstraint("ck_matches_schedule", "scheduled_end > scheduled_start");
                    table.ForeignKey(
                        name: "fk_matches_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "session_plan_item_players",
                columns: table => new
                {
                    session_plan_item_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_session_plan_item_players", x => new { x.session_plan_item_id, x.player_id });
                    table.ForeignKey(
                        name: "fk_session_plan_item_players_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_session_plan_item_players_session_plan_items_session_plan_i",
                        column: x => x.session_plan_item_id,
                        principalTable: "session_plan_items",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            // ---------- 3) ConversiÃ³n de datos existentes ----------
            migrationBuilder.Sql("""
                UPDATE public.session_players SET id = gen_random_uuid() WHERE id IS NULL;
                UPDATE public.effort_entries SET id = gen_random_uuid() WHERE id IS NULL;

                -- Sesiones existentes: Open -> InProgress, Closed -> Completed; programadas = fecha real de inicio.
                UPDATE public.sessions
                SET scheduled_start = started_at,
                    scheduled_end = GREATEST(COALESCE(ended_at, started_at + interval '90 minutes'), started_at + interval '1 minute');
                UPDATE public.sessions
                SET status = CASE status WHEN 'Open' THEN 'InProgress' WHEN 'Closed' THEN 'Completed' ELSE status END;

                -- Planes viejos de reto medible: el reto pasa a ser un bloque del plan.
                INSERT INTO public.training_plan_items
                    (id, academy_id, plan_id, kind, challenge_definition_id, name, description, duration_seconds, rest_seconds, sets, sort_order, created_at, updated_at)
                SELECT gen_random_uuid(), p.academy_id, p.id, 'Challenge', p.challenge_definition_id,
                       COALESCE(cd.name, 'Reto medible'), cd.protocol, 0, 0, 1,
                       COALESCE((SELECT MAX(i.sort_order) + 1 FROM public.training_plan_items i WHERE i.plan_id = p.id), 0),
                       now(), now()
                FROM public.training_plans p
                LEFT JOIN public.challenge_definitions cd ON cd.id = p.challenge_definition_id
                WHERE p.challenge_definition_id IS NOT NULL;

                -- Sesiones viejas de reto medible: el reto pasa a ser un bloque ejecutable de la prÃ¡ctica.
                INSERT INTO public.session_plan_items
                    (id, academy_id, session_id, kind, challenge_definition_id, name, description, duration_seconds, rest_seconds, sets, sort_order, status, created_at, updated_at)
                SELECT gen_random_uuid(), s.academy_id, s.id, 'Challenge', s.challenge_definition_id,
                       COALESCE(cd.name, 'Reto medible'), cd.protocol, 0, 0, 1,
                       COALESCE((SELECT MAX(i.sort_order) + 1 FROM public.session_plan_items i WHERE i.session_id = s.id), 0),
                       'Pending', now(), now()
                FROM public.sessions s
                LEFT JOIN public.challenge_definitions cd ON cd.id = s.challenge_definition_id
                WHERE s.session_type = 'MeasurableChallenge' AND s.challenge_definition_id IS NOT NULL;

                -- Partidos viejos (sesiones con tipo Match) pasan a la tabla propia de partidos.
                INSERT INTO public.matches
                    (id, academy_id, team_id, opponent, location, status, scheduled_start, scheduled_end, started_at, ended_at,
                     sets_json, team_score, opponent_score, notes, created_by_user_id, created_at, updated_at, closed_at, closed_by_user_id, version)
                SELECT s.id, s.academy_id, s.team_id, COALESCE(NULLIF(trim(s.opponent), ''), 'Rival'), NULL,
                       CASE s.status WHEN 'Open' THEN 'InProgress' ELSE 'Played' END,
                       s.started_at,
                       GREATEST(COALESCE(s.ended_at, s.started_at + interval '90 minutes'), s.started_at + interval '1 minute'),
                       s.started_at, s.ended_at, s.sets_json, s.team_score, s.opponent_score, s.notes,
                       s.created_by_user_id, s.created_at, s.updated_at, s.closed_at, s.closed_by_user_id, s.version
                FROM public.sessions s
                WHERE s.session_type = 'Match';

                -- El trigger de inmutabilidad de acciones solo deja anular; para mover acciones de un partido
                -- viejo a su nueva entidad se desactiva temporalmente y se vuelve a activar al terminar.
                ALTER TABLE public.action_entries DISABLE TRIGGER USER;
                UPDATE public.action_entries SET match_id = session_id, session_id = NULL
                WHERE match_id IS NULL AND session_id IN (SELECT id FROM public.matches);
                ALTER TABLE public.action_entries ENABLE TRIGGER USER;

                UPDATE public.session_players SET match_id = session_id, session_id = NULL
                WHERE match_id IS NULL AND session_id IN (SELECT id FROM public.matches);
                UPDATE public.attendance SET match_id = session_id, session_id = NULL
                WHERE match_id IS NULL AND session_id IN (SELECT id FROM public.matches);
                UPDATE public.effort_entries SET match_id = session_id, session_id = NULL
                WHERE match_id IS NULL AND session_id IN (SELECT id FROM public.matches);
                UPDATE public.coach_comments SET session_id = NULL
                WHERE session_id IN (SELECT id FROM public.matches);

                DELETE FROM public.sessions WHERE session_type = 'Match';
                """);

            // ---------- 4) Ahora sÃ­: PKs, NOT NULL y sueltas de columnas viejas ----------
            migrationBuilder.AlterColumn<Guid>(
                name: "id", table: "session_players", type: "uuid", nullable: false,
                oldClrType: typeof(Guid), oldType: "uuid", oldNullable: true);
            migrationBuilder.AlterColumn<Guid>(
                name: "id", table: "effort_entries", type: "uuid", nullable: false,
                oldClrType: typeof(Guid), oldType: "uuid", oldNullable: true);
            migrationBuilder.AddPrimaryKey(name: "pk_session_players", table: "session_players", column: "id");
            migrationBuilder.AddPrimaryKey(name: "pk_effort_entries", table: "effort_entries", column: "id");

            migrationBuilder.DropColumn(name: "challenge_definition_id", table: "training_plans");
            migrationBuilder.DropColumn(name: "challenge_definition_id", table: "sessions");
            migrationBuilder.DropColumn(name: "opponent", table: "sessions");
            migrationBuilder.DropColumn(name: "opponent_score", table: "sessions");
            migrationBuilder.DropColumn(name: "session_type", table: "sessions");
            migrationBuilder.DropColumn(name: "sets_json", table: "sessions");
            migrationBuilder.DropColumn(name: "team_score", table: "sessions");
            migrationBuilder.DropColumn(name: "occurrence_id", table: "sessions");

            // ---------- 5) Ãndices, checks y llaves forÃ¡neas nuevas ----------
            migrationBuilder.CreateIndex(name: "ix_training_plan_items_challenge_definition_id", table: "training_plan_items", column: "challenge_definition_id");
            migrationBuilder.AddCheckConstraint(name: "ck_training_plan_items_challenge", table: "training_plan_items", sql: "kind = 'Exercise' OR challenge_definition_id IS NOT NULL");
            migrationBuilder.AddCheckConstraint(name: "ck_training_plan_items_duration", table: "training_plan_items",
                sql: "(kind = 'Exercise' AND duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1) OR (kind = 'Challenge' AND duration_seconds >= 0 AND rest_seconds >= 0 AND sets >= 1)");

            migrationBuilder.CreateIndex(name: "ix_sessions_academy_id_status", table: "sessions", columns: new[] { "academy_id", "status" });
            migrationBuilder.CreateIndex(name: "ix_sessions_academy_id_team_id_scheduled_start", table: "sessions", columns: new[] { "academy_id", "team_id", "scheduled_start" });
            migrationBuilder.CreateIndex(name: "ix_sessions_plan_template_id", table: "sessions", column: "plan_template_id");
            migrationBuilder.AddCheckConstraint(name: "ck_sessions_schedule", table: "sessions", sql: "scheduled_end > scheduled_start");

            migrationBuilder.CreateIndex(name: "ix_session_players_match_id_player_id", table: "session_players", columns: new[] { "match_id", "player_id" }, unique: true, filter: "\"match_id\" IS NOT NULL");
            migrationBuilder.CreateIndex(name: "ix_session_players_session_id_player_id", table: "session_players", columns: new[] { "session_id", "player_id" }, unique: true, filter: "\"session_id\" IS NOT NULL");
            migrationBuilder.AddCheckConstraint(name: "ck_session_players_activity", table: "session_players", sql: "(session_id IS NOT NULL) <> (match_id IS NOT NULL)");

            migrationBuilder.CreateIndex(name: "ix_session_plan_items_challenge_definition_id", table: "session_plan_items", column: "challenge_definition_id");
            migrationBuilder.AddCheckConstraint(name: "ck_session_plan_items_challenge", table: "session_plan_items", sql: "kind = 'Exercise' OR challenge_definition_id IS NOT NULL");
            migrationBuilder.AddCheckConstraint(name: "ck_session_plan_items_duration", table: "session_plan_items",
                sql: "(kind = 'Exercise' AND duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1) OR (kind = 'Challenge' AND duration_seconds >= 0 AND rest_seconds >= 0 AND sets >= 1)");

            migrationBuilder.CreateIndex(name: "ix_effort_entries_match_id_player_id", table: "effort_entries", columns: new[] { "match_id", "player_id" }, unique: true, filter: "\"match_id\" IS NOT NULL");
            migrationBuilder.CreateIndex(name: "ix_effort_entries_session_id_player_id", table: "effort_entries", columns: new[] { "session_id", "player_id" }, unique: true, filter: "\"session_id\" IS NOT NULL");
            migrationBuilder.AddCheckConstraint(name: "ck_effort_entries_activity", table: "effort_entries", sql: "(session_id IS NOT NULL) <> (match_id IS NOT NULL)");

            migrationBuilder.CreateIndex(name: "ix_attendance_match_id_player_id", table: "attendance", columns: new[] { "match_id", "player_id" }, unique: true, filter: "\"match_id\" IS NOT NULL");
            migrationBuilder.CreateIndex(name: "ix_attendance_session_id_player_id", table: "attendance", columns: new[] { "session_id", "player_id" }, unique: true, filter: "\"session_id\" IS NOT NULL");
            migrationBuilder.AddCheckConstraint(name: "ck_attendance_activity", table: "attendance", sql: "(session_id IS NOT NULL) <> (match_id IS NOT NULL)");

            migrationBuilder.CreateIndex(name: "ix_action_entries_academy_id_match_id", table: "action_entries", columns: new[] { "academy_id", "match_id" });
            migrationBuilder.CreateIndex(name: "ix_action_entries_match_id", table: "action_entries", column: "match_id");
            migrationBuilder.CreateIndex(name: "ix_action_entries_session_plan_item_id", table: "action_entries", column: "session_plan_item_id");
            migrationBuilder.AddCheckConstraint(name: "ck_action_entries_activity", table: "action_entries", sql: "(session_id IS NOT NULL) <> (match_id IS NOT NULL)");
            migrationBuilder.AddCheckConstraint(name: "ck_action_entries_challenge_scope", table: "action_entries", sql: "session_plan_item_id IS NULL OR (session_id IS NOT NULL AND match_id IS NULL)");

            migrationBuilder.CreateIndex(name: "ix_matches_academy_id_status", table: "matches", columns: new[] { "academy_id", "status" });
            migrationBuilder.CreateIndex(name: "ix_matches_academy_id_team_id_scheduled_start", table: "matches", columns: new[] { "academy_id", "team_id", "scheduled_start" });
            migrationBuilder.CreateIndex(name: "ix_matches_team_id", table: "matches", column: "team_id");
            migrationBuilder.CreateIndex(name: "ix_session_plan_item_players_academy_id", table: "session_plan_item_players", column: "academy_id");
            migrationBuilder.CreateIndex(name: "ix_session_plan_item_players_player_id", table: "session_plan_item_players", column: "player_id");

            migrationBuilder.AddForeignKey(name: "fk_action_entries_matches_match_id", table: "action_entries", column: "match_id", principalTable: "matches", principalColumn: "id", onDelete: ReferentialAction.Cascade);
            migrationBuilder.AddForeignKey(name: "fk_action_entries_session_plan_items_session_plan_item_id", table: "action_entries", column: "session_plan_item_id", principalTable: "session_plan_items", principalColumn: "id", onDelete: ReferentialAction.SetNull);
            migrationBuilder.AddForeignKey(name: "fk_attendance_matches_match_id", table: "attendance", column: "match_id", principalTable: "matches", principalColumn: "id", onDelete: ReferentialAction.Cascade);
            migrationBuilder.AddForeignKey(name: "fk_effort_entries_matches_match_id", table: "effort_entries", column: "match_id", principalTable: "matches", principalColumn: "id", onDelete: ReferentialAction.Cascade);
            migrationBuilder.AddForeignKey(name: "fk_session_plan_items_challenge_definitions_challenge_definiti", table: "session_plan_items", column: "challenge_definition_id", principalTable: "challenge_definitions", principalColumn: "id", onDelete: ReferentialAction.SetNull);
            migrationBuilder.AddForeignKey(name: "fk_session_players_matches_match_id", table: "session_players", column: "match_id", principalTable: "matches", principalColumn: "id", onDelete: ReferentialAction.Cascade);
            migrationBuilder.AddForeignKey(name: "fk_sessions_training_plans_plan_template_id", table: "sessions", column: "plan_template_id", principalTable: "training_plans", principalColumn: "id", onDelete: ReferentialAction.SetNull);
            migrationBuilder.AddForeignKey(name: "fk_training_plan_items_challenge_definitions_challenge_definit", table: "training_plan_items", column: "challenge_definition_id", principalTable: "challenge_definitions", principalColumn: "id", onDelete: ReferentialAction.SetNull);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "fk_action_entries_matches_match_id",
                table: "action_entries");

            migrationBuilder.DropForeignKey(
                name: "fk_action_entries_session_plan_items_session_plan_item_id",
                table: "action_entries");

            migrationBuilder.DropForeignKey(
                name: "fk_attendance_matches_match_id",
                table: "attendance");

            migrationBuilder.DropForeignKey(
                name: "fk_effort_entries_matches_match_id",
                table: "effort_entries");

            migrationBuilder.DropForeignKey(
                name: "fk_session_plan_items_challenge_definitions_challenge_definiti",
                table: "session_plan_items");

            migrationBuilder.DropForeignKey(
                name: "fk_session_players_matches_match_id",
                table: "session_players");

            migrationBuilder.DropForeignKey(
                name: "fk_sessions_training_plans_plan_template_id",
                table: "sessions");

            migrationBuilder.DropForeignKey(
                name: "fk_training_plan_items_challenge_definitions_challenge_definit",
                table: "training_plan_items");

            migrationBuilder.DropTable(
                name: "matches");

            migrationBuilder.DropTable(
                name: "session_plan_item_players");

            migrationBuilder.DropIndex(
                name: "ix_training_plan_items_challenge_definition_id",
                table: "training_plan_items");

            migrationBuilder.DropCheckConstraint(
                name: "ck_training_plan_items_challenge",
                table: "training_plan_items");

            migrationBuilder.DropCheckConstraint(
                name: "ck_training_plan_items_duration",
                table: "training_plan_items");

            migrationBuilder.DropIndex(
                name: "ix_sessions_academy_id_status",
                table: "sessions");

            migrationBuilder.DropIndex(
                name: "ix_sessions_academy_id_team_id_scheduled_start",
                table: "sessions");

            migrationBuilder.DropIndex(
                name: "ix_sessions_plan_template_id",
                table: "sessions");

            migrationBuilder.DropCheckConstraint(
                name: "ck_sessions_schedule",
                table: "sessions");

            migrationBuilder.DropPrimaryKey(
                name: "pk_session_players",
                table: "session_players");

            migrationBuilder.DropIndex(
                name: "ix_session_players_match_id_player_id",
                table: "session_players");

            migrationBuilder.DropIndex(
                name: "ix_session_players_session_id_player_id",
                table: "session_players");

            migrationBuilder.DropCheckConstraint(
                name: "ck_session_players_activity",
                table: "session_players");

            migrationBuilder.DropIndex(
                name: "ix_session_plan_items_challenge_definition_id",
                table: "session_plan_items");

            migrationBuilder.DropCheckConstraint(
                name: "ck_session_plan_items_challenge",
                table: "session_plan_items");

            migrationBuilder.DropCheckConstraint(
                name: "ck_session_plan_items_duration",
                table: "session_plan_items");

            migrationBuilder.DropPrimaryKey(
                name: "pk_effort_entries",
                table: "effort_entries");

            migrationBuilder.DropIndex(
                name: "ix_effort_entries_match_id_player_id",
                table: "effort_entries");

            migrationBuilder.DropIndex(
                name: "ix_effort_entries_session_id_player_id",
                table: "effort_entries");

            migrationBuilder.DropCheckConstraint(
                name: "ck_effort_entries_activity",
                table: "effort_entries");

            migrationBuilder.DropIndex(
                name: "ix_attendance_match_id_player_id",
                table: "attendance");

            migrationBuilder.DropIndex(
                name: "ix_attendance_session_id_player_id",
                table: "attendance");

            migrationBuilder.DropCheckConstraint(
                name: "ck_attendance_activity",
                table: "attendance");

            migrationBuilder.DropIndex(
                name: "ix_action_entries_academy_id_match_id",
                table: "action_entries");

            migrationBuilder.DropIndex(
                name: "ix_action_entries_match_id",
                table: "action_entries");

            migrationBuilder.DropIndex(
                name: "ix_action_entries_session_plan_item_id",
                table: "action_entries");

            migrationBuilder.DropCheckConstraint(
                name: "ck_action_entries_activity",
                table: "action_entries");

            migrationBuilder.DropCheckConstraint(
                name: "ck_action_entries_challenge_scope",
                table: "action_entries");

            migrationBuilder.DropColumn(
                name: "challenge_definition_id",
                table: "training_plan_items");

            migrationBuilder.DropColumn(
                name: "kind",
                table: "training_plan_items");

            migrationBuilder.DropColumn(
                name: "scheduled_end",
                table: "sessions");

            migrationBuilder.DropColumn(
                name: "scheduled_start",
                table: "sessions");

            migrationBuilder.DropColumn(
                name: "id",
                table: "session_players");

            migrationBuilder.DropColumn(
                name: "match_id",
                table: "session_players");

            migrationBuilder.DropColumn(
                name: "challenge_definition_id",
                table: "session_plan_items");

            migrationBuilder.DropColumn(
                name: "kind",
                table: "session_plan_items");

            migrationBuilder.DropColumn(
                name: "id",
                table: "effort_entries");

            migrationBuilder.DropColumn(
                name: "match_id",
                table: "effort_entries");

            migrationBuilder.DropColumn(
                name: "match_id",
                table: "attendance");

            migrationBuilder.DropColumn(
                name: "match_id",
                table: "action_entries");

            migrationBuilder.DropColumn(
                name: "session_plan_item_id",
                table: "action_entries");

            migrationBuilder.RenameColumn(
                name: "plan_template_id",
                table: "sessions",
                newName: "occurrence_id");

            migrationBuilder.AddColumn<Guid>(
                name: "challenge_definition_id",
                table: "training_plans",
                type: "uuid",
                nullable: true);

            migrationBuilder.AlterColumn<DateTimeOffset>(
                name: "started_at",
                table: "sessions",
                type: "timestamp with time zone",
                nullable: false,
                defaultValue: new DateTimeOffset(new DateTime(1, 1, 1, 0, 0, 0, 0, DateTimeKind.Unspecified), new TimeSpan(0, 0, 0, 0, 0)),
                oldClrType: typeof(DateTimeOffset),
                oldType: "timestamp with time zone",
                oldNullable: true);

            migrationBuilder.AlterColumn<string>(
                name: "notes",
                table: "sessions",
                type: "text",
                nullable: true,
                oldClrType: typeof(string),
                oldType: "character varying(1000)",
                oldMaxLength: 1000,
                oldNullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "challenge_definition_id",
                table: "sessions",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "opponent",
                table: "sessions",
                type: "character varying(150)",
                maxLength: 150,
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "opponent_score",
                table: "sessions",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "session_type",
                table: "sessions",
                type: "character varying(30)",
                maxLength: 30,
                nullable: false,
                defaultValue: "");

            migrationBuilder.AddColumn<string>(
                name: "sets_json",
                table: "sessions",
                type: "jsonb",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "team_score",
                table: "sessions",
                type: "integer",
                nullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id",
                table: "session_players",
                type: "uuid",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"),
                oldClrType: typeof(Guid),
                oldType: "uuid",
                oldNullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id",
                table: "effort_entries",
                type: "uuid",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"),
                oldClrType: typeof(Guid),
                oldType: "uuid",
                oldNullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id",
                table: "attendance",
                type: "uuid",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"),
                oldClrType: typeof(Guid),
                oldType: "uuid",
                oldNullable: true);

            migrationBuilder.AlterColumn<Guid>(
                name: "session_id",
                table: "action_entries",
                type: "uuid",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"),
                oldClrType: typeof(Guid),
                oldType: "uuid",
                oldNullable: true);

            migrationBuilder.AddPrimaryKey(
                name: "pk_session_players",
                table: "session_players",
                columns: new[] { "session_id", "player_id" });

            migrationBuilder.AddPrimaryKey(
                name: "pk_effort_entries",
                table: "effort_entries",
                columns: new[] { "session_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_training_plans_challenge_definition_id",
                table: "training_plans",
                column: "challenge_definition_id");

            migrationBuilder.AddCheckConstraint(
                name: "ck_training_plan_items_duration",
                table: "training_plan_items",
                sql: "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");

            migrationBuilder.CreateIndex(
                name: "ix_sessions_academy_id_team_id_started_at",
                table: "sessions",
                columns: new[] { "academy_id", "team_id", "started_at" });

            migrationBuilder.CreateIndex(
                name: "ix_sessions_occurrence_id",
                table: "sessions",
                column: "occurrence_id",
                unique: true,
                filter: "\"occurrence_id\" IS NOT NULL");

            migrationBuilder.AddCheckConstraint(
                name: "ck_session_plan_items_duration",
                table: "session_plan_items",
                sql: "duration_seconds >= 1 AND rest_seconds >= 0 AND sets >= 1");

            migrationBuilder.CreateIndex(
                name: "ix_attendance_session_id_player_id",
                table: "attendance",
                columns: new[] { "session_id", "player_id" },
                unique: true);

            migrationBuilder.AddForeignKey(
                name: "fk_sessions_event_occurrences_occurrence_id",
                table: "sessions",
                column: "occurrence_id",
                principalTable: "event_occurrences",
                principalColumn: "id",
                onDelete: ReferentialAction.SetNull);

            migrationBuilder.AddForeignKey(
                name: "fk_training_plans_challenge_definitions_challenge_definition_id",
                table: "training_plans",
                column: "challenge_definition_id",
                principalTable: "challenge_definitions",
                principalColumn: "id",
                onDelete: ReferentialAction.SetNull);
        }
    }
}
