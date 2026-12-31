using System;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

namespace VoleyApp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Phase4Cuotas : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "fees",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    team_id = table.Column<Guid>(type: "uuid", nullable: true),
                    name = table.Column<string>(type: "character varying(150)", maxLength: 150, nullable: false),
                    purpose = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: false),
                    amount = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    frequency = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    starts_on = table.Column<DateOnly>(type: "date", nullable: false),
                    ends_on = table.Column<DateOnly>(type: "date", nullable: true),
                    goal_amount = table.Column<decimal>(type: "numeric(12,2)", nullable: true),
                    goal_description = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    rules_text = table.Column<string>(type: "text", nullable: false),
                    rule_version = table.Column<int>(type: "integer", nullable: false),
                    delivery_method = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    ball_price = table.Column<decimal>(type: "numeric(12,2)", nullable: true),
                    status = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fees", x => x.id);
                    table.CheckConstraint("ck_fees_amount_positive", "amount > 0");
                    table.CheckConstraint("ck_fees_purpose_required", "length(btrim(purpose)) > 0");
                    table.ForeignKey(
                        name: "fk_fees_teams_team_id",
                        column: x => x.team_id,
                        principalTable: "teams",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "fee_charges",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    period_key = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    period_start = table.Column<DateOnly>(type: "date", nullable: false),
                    due_date = table.Column<DateOnly>(type: "date", nullable: false),
                    amount = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fee_charges", x => x.id);
                    table.ForeignKey(
                        name: "fk_fee_charges_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_fee_charges_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "fee_deliveries",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    round_no = table.Column<int>(type: "integer", nullable: false),
                    unit_cost = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    delivered_on = table.Column<DateOnly>(type: "date", nullable: false),
                    delivered_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    guardian_confirmed_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: true),
                    guardian_confirmed_by_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    notes = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fee_deliveries", x => x.id);
                    table.ForeignKey(
                        name: "fk_fee_deliveries_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_fee_deliveries_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "fee_events",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    type = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    payload_json = table.Column<string>(type: "jsonb", nullable: false),
                    actor_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fee_events", x => x.id);
                    table.ForeignKey(
                        name: "fk_fee_events_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "fee_lottery_draws",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    round_no = table.Column<int>(type: "integer", nullable: false),
                    method = table.Column<string>(type: "text", nullable: false),
                    seed = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    algorithm = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    drawn_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    drawn_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    result_json = table.Column<string>(type: "jsonb", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fee_lottery_draws", x => x.id);
                    table.ForeignKey(
                        name: "fk_fee_lottery_draws_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "fee_participants",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    joined_on = table.Column<DateOnly>(type: "date", nullable: false),
                    status = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    start_mode = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    withdrawn_on = table.Column<DateOnly>(type: "date", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    updated_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    version = table.Column<long>(type: "bigint", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fee_participants", x => x.id);
                    table.ForeignKey(
                        name: "fk_fee_participants_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_fee_participants_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "ledger_entries",
                columns: table => new
                {
                    id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: true),
                    entry_type = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: false),
                    amount = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    pot_amount = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    occurred_on = table.Column<DateOnly>(type: "date", nullable: false),
                    charge_id = table.Column<Guid>(type: "uuid", nullable: true),
                    payment_id = table.Column<Guid>(type: "uuid", nullable: true),
                    delivery_id = table.Column<Guid>(type: "uuid", nullable: true),
                    reverses_entry_id = table.Column<long>(type: "bigint", nullable: true),
                    memo = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    created_by_user_id = table.Column<Guid>(type: "uuid", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_ledger_entries", x => x.id);
                    table.ForeignKey(
                        name: "fk_ledger_entries_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "payments",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    amount = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    paid_on = table.Column<DateOnly>(type: "date", nullable: false),
                    method = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    reference = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: true),
                    receipt_file_id = table.Column<Guid>(type: "uuid", nullable: true),
                    registered_by_membership_id = table.Column<Guid>(type: "uuid", nullable: false),
                    notes = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    corrects_payment_id = table.Column<Guid>(type: "uuid", nullable: true),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_payments", x => x.id);
                    table.CheckConstraint("ck_payments_amount_positive", "amount > 0");
                    table.ForeignKey(
                        name: "fk_payments_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "fk_payments_players_player_id",
                        column: x => x.player_id,
                        principalTable: "players",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "fee_rule_acceptances",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_participant_id = table.Column<Guid>(type: "uuid", nullable: false),
                    guardian_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    rule_version = table.Column<int>(type: "integer", nullable: false),
                    rules_text_hash = table.Column<string>(type: "character varying(128)", maxLength: 128, nullable: false),
                    accepted_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    evidence_json = table.Column<string>(type: "jsonb", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fee_rule_acceptances", x => x.id);
                    table.ForeignKey(
                        name: "fk_fee_rule_acceptances_fee_participants_fee_participant_id",
                        column: x => x.fee_participant_id,
                        principalTable: "fee_participants",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "fee_withdrawals",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_id = table.Column<Guid>(type: "uuid", nullable: false),
                    fee_participant_id = table.Column<Guid>(type: "uuid", nullable: false),
                    player_id = table.Column<Guid>(type: "uuid", nullable: false),
                    withdrawn_on = table.Column<DateOnly>(type: "date", nullable: false),
                    has_received_ball = table.Column<bool>(type: "boolean", nullable: false),
                    decision = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    amount = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    difference_shown = table.Column<decimal>(type: "numeric(12,2)", nullable: false),
                    reason = table.Column<string>(type: "character varying(400)", maxLength: 400, nullable: false),
                    decided_by_user_id = table.Column<Guid>(type: "uuid", nullable: false),
                    created_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_fee_withdrawals", x => x.id);
                    table.ForeignKey(
                        name: "fk_fee_withdrawals_fee_participants_fee_participant_id",
                        column: x => x.fee_participant_id,
                        principalTable: "fee_participants",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "fk_fee_withdrawals_fees_fee_id",
                        column: x => x.fee_id,
                        principalTable: "fees",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "payment_reversals",
                columns: table => new
                {
                    id = table.Column<Guid>(type: "uuid", nullable: false),
                    academy_id = table.Column<Guid>(type: "uuid", nullable: false),
                    payment_id = table.Column<Guid>(type: "uuid", nullable: false),
                    reason = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: false),
                    reversed_by_membership_id = table.Column<Guid>(type: "uuid", nullable: false),
                    reversed_at = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("pk_payment_reversals", x => x.id);
                    table.ForeignKey(
                        name: "fk_payment_reversals_payments_payment_id",
                        column: x => x.payment_id,
                        principalTable: "payments",
                        principalColumn: "id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "ix_fee_charges_academy_id_player_id",
                table: "fee_charges",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_fee_charges_fee_id_player_id_period_key",
                table: "fee_charges",
                columns: new[] { "fee_id", "player_id", "period_key" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_fee_charges_player_id",
                table: "fee_charges",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_fee_deliveries_academy_id_fee_id",
                table: "fee_deliveries",
                columns: new[] { "academy_id", "fee_id" });

            migrationBuilder.CreateIndex(
                name: "ix_fee_deliveries_fee_id_player_id_round_no",
                table: "fee_deliveries",
                columns: new[] { "fee_id", "player_id", "round_no" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_fee_deliveries_player_id",
                table: "fee_deliveries",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_fee_events_academy_id_fee_id",
                table: "fee_events",
                columns: new[] { "academy_id", "fee_id" });

            migrationBuilder.CreateIndex(
                name: "ix_fee_events_fee_id",
                table: "fee_events",
                column: "fee_id");

            migrationBuilder.CreateIndex(
                name: "ix_fee_lottery_draws_fee_id_round_no",
                table: "fee_lottery_draws",
                columns: new[] { "fee_id", "round_no" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_fee_participants_academy_id_player_id",
                table: "fee_participants",
                columns: new[] { "academy_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_fee_participants_fee_id_player_id",
                table: "fee_participants",
                columns: new[] { "fee_id", "player_id" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_fee_participants_player_id",
                table: "fee_participants",
                column: "player_id");

            migrationBuilder.CreateIndex(
                name: "ix_fee_rule_acceptances_academy_id_fee_participant_id",
                table: "fee_rule_acceptances",
                columns: new[] { "academy_id", "fee_participant_id" });

            migrationBuilder.CreateIndex(
                name: "ix_fee_rule_acceptances_fee_participant_id",
                table: "fee_rule_acceptances",
                column: "fee_participant_id");

            migrationBuilder.CreateIndex(
                name: "ix_fee_withdrawals_academy_id_fee_id",
                table: "fee_withdrawals",
                columns: new[] { "academy_id", "fee_id" });

            migrationBuilder.CreateIndex(
                name: "ix_fee_withdrawals_fee_id",
                table: "fee_withdrawals",
                column: "fee_id");

            migrationBuilder.CreateIndex(
                name: "ix_fee_withdrawals_fee_participant_id",
                table: "fee_withdrawals",
                column: "fee_participant_id");

            migrationBuilder.CreateIndex(
                name: "ix_fees_academy_id_status",
                table: "fees",
                columns: new[] { "academy_id", "status" });

            migrationBuilder.CreateIndex(
                name: "ix_fees_team_id",
                table: "fees",
                column: "team_id");

            migrationBuilder.CreateIndex(
                name: "ix_ledger_entries_academy_id_fee_id_player_id",
                table: "ledger_entries",
                columns: new[] { "academy_id", "fee_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_ledger_entries_fee_id",
                table: "ledger_entries",
                column: "fee_id");

            migrationBuilder.CreateIndex(
                name: "ix_payment_reversals_academy_id",
                table: "payment_reversals",
                column: "academy_id");

            migrationBuilder.CreateIndex(
                name: "ix_payment_reversals_payment_id",
                table: "payment_reversals",
                column: "payment_id",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "ix_payments_academy_id_fee_id_player_id",
                table: "payments",
                columns: new[] { "academy_id", "fee_id", "player_id" });

            migrationBuilder.CreateIndex(
                name: "ix_payments_fee_id",
                table: "payments",
                column: "fee_id");

            migrationBuilder.CreateIndex(
                name: "ix_payments_player_id",
                table: "payments",
                column: "player_id");

            ApplyPhase4Security(migrationBuilder);
        }

        /// <summary>RLS por academia, tablas de dinero append-only y salvaguarda de caja no negativa.</summary>
        private static void ApplyPhase4Security(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(
                """
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY[
                    'fees','fee_participants','fee_rule_acceptances','fee_charges','payments','payment_reversals',
                    'ledger_entries','fee_deliveries','fee_lottery_draws','fee_withdrawals','fee_events']
                  LOOP
                    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
                    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
                    EXECUTE format(
                      'CREATE POLICY tenant_isolation ON public.%I USING (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid) WITH CHECK (academy_id = nullif(current_setting(''app.academy_id'', true), '''')::uuid)',
                      t);
                  END LOOP;
                END $$;

                -- Dinero e historial: append-only (no se edita ni se borra; corregir = reversar + registrar de nuevo).
                DO $$
                DECLARE t text;
                BEGIN
                  FOREACH t IN ARRAY ARRAY[
                    'ledger_entries','payments','payment_reversals','fee_charges',
                    'fee_rule_acceptances','fee_lottery_draws','fee_withdrawals','fee_events']
                  LOOP
                    EXECUTE format('CREATE TRIGGER trg_%s_append_only BEFORE UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation()', t, t);
                  END LOOP;
                END $$;

                -- La caja de la cuota nunca puede quedar negativa: saldo = pagos − compras − devoluciones.
                CREATE OR REPLACE FUNCTION public.assert_fee_pot_non_negative() RETURNS trigger
                LANGUAGE plpgsql AS $$
                DECLARE bal numeric(14,2);
                BEGIN
                  SELECT COALESCE(SUM(pot_amount), 0) INTO bal FROM public.ledger_entries WHERE fee_id = NEW.fee_id;
                  IF bal < 0 THEN
                    RAISE EXCEPTION 'El saldo de la cuota no puede ser negativo (saldo %)', bal USING ERRCODE = 'check_violation';
                  END IF;
                  RETURN NULL;
                END $$;

                CREATE TRIGGER trg_ledger_entries_pot_non_negative
                  AFTER INSERT ON public.ledger_entries
                  FOR EACH ROW EXECUTE FUNCTION public.assert_fee_pot_non_negative();
                """);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "fee_charges");

            migrationBuilder.DropTable(
                name: "fee_deliveries");

            migrationBuilder.DropTable(
                name: "fee_events");

            migrationBuilder.DropTable(
                name: "fee_lottery_draws");

            migrationBuilder.DropTable(
                name: "fee_rule_acceptances");

            migrationBuilder.DropTable(
                name: "fee_withdrawals");

            migrationBuilder.DropTable(
                name: "ledger_entries");

            migrationBuilder.DropTable(
                name: "payment_reversals");

            migrationBuilder.DropTable(
                name: "fee_participants");

            migrationBuilder.DropTable(
                name: "payments");

            migrationBuilder.DropTable(
                name: "fees");
        }
    }
}
