using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Peary.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class AddReminders : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // By hand: SQL Server can't alter a rowversion column. Every row starts with the same version, which is
            // fine: it's compared with the row's own
            migrationBuilder.DropColumn(
                name: "Version",
                table: "Tasks");

            migrationBuilder.AddColumn<Guid>(
                name: "Version",
                table: "Tasks",
                type: "uniqueidentifier",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"));

            migrationBuilder.AddColumn<DateTime>(
                name: "ReminderAt",
                table: "Tasks",
                type: "datetime2",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "ReminderScheduledFor",
                table: "Tasks",
                type: "datetime2",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "ReminderSentFor",
                table: "Tasks",
                type: "datetime2",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "ReminderAt",
                table: "Events",
                type: "datetime2",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "ReminderScheduledFor",
                table: "Events",
                type: "datetime2",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "ReminderSentFor",
                table: "Events",
                type: "datetime2",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "Version",
                table: "Events",
                type: "uniqueidentifier",
                nullable: false,
                defaultValue: new Guid("00000000-0000-0000-0000-000000000000"));

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_ReminderAt_Id",
                table: "Tasks",
                columns: new[] { "ReminderAt", "Id" },
                filter: "[ReminderAt] IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_UncomputedReminder",
                table: "Tasks",
                column: "Id",
                filter: "[ReminderMinutesBefore] IS NOT NULL AND [ReminderAt] IS NULL AND [Status] = 'Open'");

            migrationBuilder.CreateIndex(
                name: "IX_Events_ReminderAt_Id",
                table: "Events",
                columns: new[] { "ReminderAt", "Id" },
                filter: "[ReminderAt] IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "IX_Events_UncomputedReminder",
                table: "Events",
                column: "Id",
                filter: "[ReminderMinutesBefore] IS NOT NULL AND [ReminderAt] IS NULL");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_Tasks_ReminderAt_Id",
                table: "Tasks");

            migrationBuilder.DropIndex(
                name: "IX_Tasks_UncomputedReminder",
                table: "Tasks");

            migrationBuilder.DropIndex(
                name: "IX_Events_ReminderAt_Id",
                table: "Events");

            migrationBuilder.DropIndex(
                name: "IX_Events_UncomputedReminder",
                table: "Events");

            migrationBuilder.DropColumn(
                name: "ReminderAt",
                table: "Tasks");

            migrationBuilder.DropColumn(
                name: "ReminderScheduledFor",
                table: "Tasks");

            migrationBuilder.DropColumn(
                name: "ReminderSentFor",
                table: "Tasks");

            migrationBuilder.DropColumn(
                name: "ReminderAt",
                table: "Events");

            migrationBuilder.DropColumn(
                name: "ReminderScheduledFor",
                table: "Events");

            migrationBuilder.DropColumn(
                name: "ReminderSentFor",
                table: "Events");

            migrationBuilder.DropColumn(
                name: "Version",
                table: "Events");

            migrationBuilder.DropColumn(
                name: "Version",
                table: "Tasks");

            migrationBuilder.AddColumn<byte[]>(
                name: "Version",
                table: "Tasks",
                type: "rowversion",
                rowVersion: true,
                nullable: false);
        }
    }
}
