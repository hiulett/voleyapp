using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace VoleyApp.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class Phase5CuotasEliminacion : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTimeOffset>(
                name: "deleted_at",
                table: "fees",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "deleted_by_user_id",
                table: "fees",
                type: "uuid",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "deleted_at",
                table: "fees");

            migrationBuilder.DropColumn(
                name: "deleted_by_user_id",
                table: "fees");
        }
    }
}
