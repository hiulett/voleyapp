using System;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

namespace VoleyApp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Phase2Cancha : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<long>(
                name: "server_seq",
                table: "teams",
                type: "bigint",
                nullable: false,
                defaultValue: 0L)
                .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn);

            migrationBuilder.AddColumn<long>(
                name: "server_seq",
                table: "team_players",
                type: "bigint",
                nullable: false,
                defaultValue: 0L)
                .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn);

            migrationBuilder.AddColumn<long>(
                name: "server_seq",
                table: "players",
                type: "bigint",
                nullable: false,
                defaultValue: 0L)
                .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn);

            migrationBuilder.AddColumn<long>(
                name: "server_seq",
                table: "categories",
                type: "bigint",
                nullable: false,
                defaultValue: 0L)
                .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn);

            migrationBuilder.CreateTable(
                name: "challenge_definitions",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    name = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: false),
                    description = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    fundamental = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    attempts = table.Column<int>(type: "integer", nullable: false),
                    protocol = table.Column<string>(type: "text", nullable: false),
                    unit = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: true),
                    is_active = table.Column<bool>(type: "boolean", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_challenge_definitions", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "events",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: false),
                    type = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    title = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: false),
                    location = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: true),
                    starts_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    ends_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    recurrence_type = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    recurrence_days = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: true),
                    recurrence_until = table.Column<DateOnly>(type: "date", nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_events", x => x.id);
                    table.ForeignKey(
                        name: "fk_events_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "physical_test_definitions",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    name = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: false),
                    protocol = table.Column<string>(type: "text", nullable: false),
                    unit = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    frequency_months = table.Column<int>(type: "integer", nullable: true),
                    is_active = table.Column<bool>(type: "boolean", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_physical_test_definitions", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "processed_mutations",
                columns: table => new
                {
                    mutation_id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    device_id = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    entity_type = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    result_json = table.Column<string>(type: "jsonb", nullable: false),
                    processed_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_processed_mutations", x => x.mutation_id);
                });

            migrationBuilder.CreateTable(
                name: "sync_conflicts",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    entity_type = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    entity_id = table.Column<Guid>(type: "uuid", nullable: false),
                    base_version = table.Column<long>(type: "bigint", nullable: true),
                    server_version = table.Column<long>(type: "bigint", nullable: false),
                    client_payload_json = table.Column<string>(type: "jsonb", nullable: false),
                    server_payload_json = table.Column<string>(type: "jsonb", nullable: false),
                    client_mutation_id = table.Column<Guid>(type: "uuid", nullable: false),
                    device_id = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    resolved_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    resolution = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    resolved_payload_json = table.Column<string>(type: "jsonb", nullable: true),
                    resolved_by_user_id = table.Column<Guid>(type: "uuid", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_sync_conflicts", x => x.id);
                });

            migrationBuilder.CreateTable(
                name: "event_occurrences",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    event_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: false),
                    originally_starts_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    starts_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    ends_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    location = table.Column<string>(type: "text", nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    change_reason = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_event_occurrences", x => x.id);
                    table.ForeignKey(
                        name: "fk_event_occurrences_events_event_id",
                        column: x => x.event_id,
                        principalTable: "events",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_event_occurrences_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "physical_test_results",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    definition_id = table.Column<Guid>(type: "uuid", nullable: false),
                    value = table.Column<decimal>(type: "numeric(10,2)", nullable: false),
                    tested_on = table.Column<DateOnly>(type: "date", nullable: false),
                    notes = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    recorded_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_physical_test_results", x => x.id);
                    table.ForeignKey(
                        name: "fk_physical_test_results_physical_test_definitions_definition_",
                        column: x => x.definition_id,
                        principalTable: "physical_test_definitions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_physical_test_results_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "absence_notices",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    occurrence_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    reason = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_absence_notices", x => x.id);
                    table.ForeignKey(
                        name: "fk_absence_notices_event_occurrences_occurrence_id",
                        column: x => x.occurrence_id,
                        principalTable: "event_occurrences",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_absence_notices_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "sessions",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: false),
                    occurrence_id = table.Column<Guid>(type: "uuid", nullable: true),
                    session_type = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    started_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    ended_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    challenge_definition_id = table.Column<Guid>(type: "uuid", nullable: true),
                    opponent = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: true),
                    sets_json = table.Column<string>(type: "jsonb", nullable: true),
                    team_score = table.Column<int>(type: "integer", nullable: true),
                    opponent_score = table.Column<int>(type: "integer", nullable: true),
                    notes = table.Column<string>(type: "text", nullable: true),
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
                    table.PrimaryKey("pk_sessions", x => x.id);
                    table.ForeignKey(
                        name: "fk_sessions_event_occurrences_occurrence_id",
                        column: x => x.occurrence_id,
                        principalTable: "event_occurrences",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "fk_sessions_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "action_entries",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    session_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fundamental = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    rating = table.Column<int>(type: "integer", nullable: false),
                    zone = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: true),
                    client_created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    voided_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    voided_by_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    void_reason = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    client_mutation_id = table.Column<Guid>(type: "uuid", nullable: true),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_action_entries", x => x.id);
                    table.ForeignKey(
                        name: "fk_action_entries_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_action_entries_sessions_session_id",
                        column: x => x.session_id,
                        principalTable: "sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "attendance",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    session_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    note = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    source = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    recorded_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    recorded_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_attendance", x => x.id);
                    table.ForeignKey(
                        name: "fk_attendance_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_attendance_sessions_session_id",
                        column: x => x.session_id,
                        principalTable: "sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "coach_comments",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    session_id = table.Column<Guid>(type: "uuid", nullable: true),
                    author_membership_id = table.Column<Guid>(type: "uuid", nullable: false),
                    body = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    deleted_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_coach_comments", x => x.id);
                    table.ForeignKey(
                        name: "fk_coach_comments_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_coach_comments_sessions_session_id",
                        column: x => x.session_id,
                        principalTable: "sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.SetNull);
                });

            migrationBuilder.CreateTable(
                name: "effort_entries",
                columns: table => new
                {
                    session_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    effort = table.Column<int>(type: "integer", nullable: false),
                    recorded_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    recorded_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_effort_entries", x => new { x.session_id, x.player_id });
                    table.CheckConstraint("ck_effort_entries_effort", "effort BETWEEN 1 AND 10");
                    table.ForeignKey(
                        name: "fk_effort_entries_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_effort_entries_sessions_session_id",
                        column: x => x.session_id,
                        principalTable: "sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "session_players",
                columns: table => new
                {
                    session_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    called_up = table.Column<bool>(type: "boolean", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false),
                    server_seq = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_session_players", x => new { x.session_id, x.player_id });
                    table.ForeignKey(
                        name: "fk_session_players_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_session_players_sessions_session_id",
                        column: x => x.session_id,
                        principalTable: "sessions",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "ix_absence_notices_academy_id_occurrence_id",
                table: "absence_notices",
                columns: new[] { "academy_id", "occurrence_id" });

            migrationBuilder.CreateIndex(
                name: "ix_absence_notices_occurrence_id",
                table: "absence_notices",
                column: "occurrence_id");

            migrationBuilder.CreateIndex(
                name: "ix_absence_notices_player_id",
                table: "absence_notices",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_action_entries_academy_id_player_id",
                table: "action_entries",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_action_entries_academy_id_session_id",
                table: "action_entries",
                columns: new[] { "academy_id", "session_id" });

            migrationBuilder.CreateIndex(
                name: "ix_action_entries_client_mutation_id",
                table: "action_entries",
                column: "client_mutation_id",
                unique: true,
                filter: "\"client_mutation_id\" IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "ix_action_entries_player_id",
                table: "action_entries",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_action_entries_session_id",
                table: "action_entries",
                column: "session_id");

            migrationBuilder.CreateIndex(
                name: "ix_attendance_academy_id_player_id",
                table: "attendance",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_attendance_player_id",
                table: "attendance",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_attendance_session_id_player_id",
                table: "attendance",
                columns: new[] { "session_id", "player_id" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_challenge_definitions_academy_id",
                table: "challenge_definitions",
                column: "academy_id");

            migrationBuilder.CreateIndex(
                name: "ix_coach_comments_academy_id_player_id",
                table: "coach_comments",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_coach_comments_player_id",
                table: "coach_comments",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_coach_comments_session_id",
                table: "coach_comments",
                column: "session_id");

            migrationBuilder.CreateIndex(
                name: "ix_effort_entries_academy_id_player_id",
                table: "effort_entries",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_effort_entries_player_id",
                table: "effort_entries",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_event_occurrences_academy_id_starts_at",
                table: "event_occurrences",
                columns: new[] { "academy_id", "starts_at" });

            migrationBuilder.CreateIndex(
                name: "ix_event_occurrences_event_id_originally_starts_at",
                table: "event_occurrences",
                columns: new[] { "event_id", "originally_starts_at" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_event_occurrences_team_id",
                table: "event_occurrences",
                column: "team_id");

            migrationBuilder.CreateIndex(
                name: "ix_events_academy_id_team_id_starts_at",
                table: "events",
                columns: new[] { "academy_id", "team_id", "starts_at" });

            migrationBuilder.CreateIndex(
                name: "ix_events_team_id",
                table: "events",
                column: "team_id");

            migrationBuilder.CreateIndex(
                name: "ix_physical_test_definitions_academy_id",
                table: "physical_test_definitions",
                column: "academy_id");

            migrationBuilder.CreateIndex(
                name: "ix_physical_test_results_academy_id_player_id",
                table: "physical_test_results",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_physical_test_results_definition_id",
                table: "physical_test_results",
                column: "definition_id");

            migrationBuilder.CreateIndex(
                name: "ix_physical_test_results_player_id_definition_id_tested_on",
                table: "physical_test_results",
                columns: new[] { "player_id", "definition_id", "tested_on" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_processed_mutations_academy_id_processed_at",
                table: "processed_mutations",
                columns: new[] { "academy_id", "processed_at" });

            migrationBuilder.CreateIndex(
                name: "ix_session_players_academy_id_player_id",
                table: "session_players",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_session_players_player_id",
                table: "session_players",
                column: "player_id");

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

            migrationBuilder.CreateIndex(
                name: "ix_sessions_team_id",
                table: "sessions",
                column: "team_id");

            migrationBuilder.CreateIndex(
                name: "ix_sync_conflicts_academy_id_resolved_at",
                table: "sync_conflicts",
                columns: new[] { "academy_id", "resolved_at" });

            ApplyPhase2Security(migrationBuilder);
        }

        /// <summary>Secuencia de sincronización (server_seq), RLS de las tablas de cancha y protección de acciones.</summary>
        private static void ApplyPhase2Security(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(
                """
                -- 1) Secuencia global de sincronización y triggers de server_seq
                CREATE SEQUENCE IF NOT EXISTS public.sync_seq;

                CREATE OR REPLACE FUNCTION public.set_server_seq() RETURNS trigger
                LANGUAGE plpgsql AS $$
                BEGIN
                  NEW.server_seq := nextval('public.sync_seq');
                  RETURN NEW;
                END $$;

                -- Las columnas server_seq las crea EF como identity; el trigger las reasigna con la secuencia global sync_seq.
                -- 1a) Backfill de filas existentes (antes de crear los triggers) con valores globalmente crecientes.
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY[
                    'categories','teams','team_players','players',
                    'events','event_occurrences','absence_notices','sessions','session_players','attendance',
                    'challenge_definitions','action_entries','effort_entries','physical_test_definitions',
                    'physical_test_results','coach_comments']
                  LOOP
                    EXECUTE format('UPDATE public.%I SET server_seq = nextval(''public.sync_seq'')', t);
                  END LOOP;
                END $$;

                -- 1b) Triggers: en cada INSERT/UPDATE asignan el siguiente valor de la secuencia global.
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY[
                    'categories','teams','team_players','players',
                    'events','event_occurrences','absence_notices','sessions','session_players','attendance',
                    'challenge_definitions','action_entries','effort_entries','physical_test_definitions',
                    'physical_test_results','coach_comments']
                  LOOP
                    EXECUTE format('DROP TRIGGER IF EXISTS trg_%s_server_seq ON public.%I', t, t);
                    EXECUTE format('CREATE TRIGGER trg_%s_server_seq BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_server_seq()', t, t);
                  END LOOP;
                END $$;

                -- 2) RLS por academia para las tablas de la Fase 2
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY[
                    'events','event_occurrences','absence_notices','sessions','session_players','attendance',
                    'challenge_definitions','action_entries','effort_entries','physical_test_definitions',
                    'physical_test_results','coach_comments','processed_mutations','sync_conflicts']
                  LOOP
                    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
                    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
                    EXECUTE format(
                      'CREATE POLICY tenant_isolation ON public.%I USING (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid) WITH CHECK (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid)',
                      t);
                  END LOOP;
                END $$;

                -- 3) action_entries: append-only; solo se permite anular (voided_at, voided_by_user_id, void_reason)
                CREATE OR REPLACE FUNCTION public.guard_action_entries() RETURNS trigger
                LANGUAGE plpgsql AS $$
                BEGIN
                  IF TG_OP = 'DELETE' THEN
                    RAISE EXCEPTION 'action_entries es append-only: no se permite borrar' USING ERRCODE = 'insufficient_privilege';
                  END IF;
                  IF OLD.voided_at IS NOT NULL THEN
                    RAISE EXCEPTION 'La accion ya fue anulada y no puede modificarse' USING ERRCODE = 'insufficient_privilege';
                  END IF;
                  IF (NEW.id, NEW.academy_id, NEW.session_id, NEW.player_id, NEW.fundamental, NEW.rating, NEW.zone,
                      NEW.client_created_at, NEW.created_by_user_id, NEW.created_at)
                     IS DISTINCT FROM
                     (OLD.id, OLD.academy_id, OLD.session_id, OLD.player_id, OLD.fundamental, OLD.rating, OLD.zone,
                      OLD.client_created_at, OLD.created_by_user_id, OLD.created_at) THEN
                    RAISE EXCEPTION 'Solo se permite anular una accion (voided_at, voided_by_user_id, void_reason)' USING ERRCODE = 'insufficient_privilege';
                  END IF;
                  RETURN NEW;
                END $$;

                CREATE TRIGGER trg_action_entries_guard
                  BEFORE UPDATE OR DELETE ON public.action_entries
                  FOR EACH ROW EXECUTE FUNCTION public.guard_action_entries();
                """);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "absence_notices");

            migrationBuilder.DropTable(
                name: "action_entries");

            migrationBuilder.DropTable(
                name: "attendance");

            migrationBuilder.DropTable(
                name: "challenge_definitions");

            migrationBuilder.DropTable(
                name: "coach_comments");

            migrationBuilder.DropTable(
                name: "effort_entries");

            migrationBuilder.DropTable(
                name: "physical_test_results");

            migrationBuilder.DropTable(
                name: "processed_mutations");

            migrationBuilder.DropTable(
                name: "session_players");

            migrationBuilder.DropTable(
                name: "sync_conflicts");

            migrationBuilder.DropTable(
                name: "physical_test_definitions");

            migrationBuilder.DropTable(
                name: "sessions");

            migrationBuilder.DropTable(
                name: "event_occurrences");

            migrationBuilder.DropTable(
                name: "events");

            migrationBuilder.DropColumn(
                name: "server_seq",
                table: "teams");

            migrationBuilder.DropColumn(
                name: "server_seq",
                table: "team_players");

            migrationBuilder.DropColumn(
                name: "server_seq",
                table: "players");

            migrationBuilder.DropColumn(
                name: "server_seq",
                table: "categories");

            migrationBuilder.Sql(
                """
                DROP FUNCTION IF EXISTS public.guard_action_entries();
                DROP FUNCTION IF EXISTS public.set_server_seq();
                DROP SEQUENCE IF EXISTS public.sync_seq;
                """);
        }
    }
}
