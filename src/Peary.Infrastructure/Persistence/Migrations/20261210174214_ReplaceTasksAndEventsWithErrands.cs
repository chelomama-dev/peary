using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Peary.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ReplaceTasksAndEventsWithErrands : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "Errands",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    GroupId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    Title = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: false),
                    Category = table.Column<string>(type: "varchar(16)", unicode: false, maxLength: 16, nullable: false),
                    Notes = table.Column<string>(type: "nvarchar(2000)", maxLength: 2000, nullable: true),
                    AssigneeId = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    Date = table.Column<DateOnly>(type: "date", nullable: false),
                    StartTime = table.Column<TimeOnly>(type: "time(0)", precision: 0, nullable: true),
                    EndTime = table.Column<TimeOnly>(type: "time(0)", precision: 0, nullable: true),
                    Location = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: true),
                    Recurrence = table.Column<string>(type: "varchar(16)", unicode: false, maxLength: 16, nullable: false),
                    DayOfMonth = table.Column<int>(type: "int", nullable: false),
                    Reminder = table.Column<string>(type: "varchar(16)", unicode: false, maxLength: 16, nullable: false),
                    ReminderAt = table.Column<DateTime>(type: "datetime2", nullable: true),
                    ReminderScheduledFor = table.Column<DateTime>(type: "datetime2", nullable: true),
                    ReminderSentFor = table.Column<DateTime>(type: "datetime2", nullable: true),
                    Status = table.Column<string>(type: "varchar(16)", unicode: false, maxLength: 16, nullable: false),
                    CompletedAt = table.Column<DateTime>(type: "datetime2", nullable: true),
                    CompletedById = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    NextErrandId = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    CreatedById = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "datetime2", nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "datetime2", nullable: false),
                    Version = table.Column<Guid>(type: "uniqueidentifier", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Errands", x => x.Id);
                    table.ForeignKey(
                        name: "FK_Errands_Groups_GroupId",
                        column: x => x.GroupId,
                        principalTable: "Groups",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_Errands_Users_AssigneeId",
                        column: x => x.AssigneeId,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_Errands_Users_CompletedById",
                        column: x => x.CompletedById,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_Errands_Users_CreatedById",
                        column: x => x.CreatedById,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "ErrandAttachments",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    GroupId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    ErrandId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    FileName = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: false),
                    ContentType = table.Column<string>(type: "nvarchar(100)", maxLength: 100, nullable: false),
                    SizeBytes = table.Column<long>(type: "bigint", nullable: false),
                    UploadedById = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    UploadedAt = table.Column<DateTime>(type: "datetime2", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ErrandAttachments", x => x.Id);
                    table.ForeignKey(
                        name: "FK_ErrandAttachments_Errands_ErrandId",
                        column: x => x.ErrandId,
                        principalTable: "Errands",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_ErrandAttachments_Users_UploadedById",
                        column: x => x.UploadedById,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_ErrandAttachments_ErrandId",
                table: "ErrandAttachments",
                column: "ErrandId");

            migrationBuilder.CreateIndex(
                name: "IX_ErrandAttachments_GroupId_ErrandId_UploadedAt_Id",
                table: "ErrandAttachments",
                columns: new[] { "GroupId", "ErrandId", "UploadedAt", "Id" });

            migrationBuilder.CreateIndex(
                name: "IX_ErrandAttachments_UploadedById",
                table: "ErrandAttachments",
                column: "UploadedById");

            migrationBuilder.CreateIndex(
                name: "IX_Errands_AssigneeId",
                table: "Errands",
                column: "AssigneeId");

            migrationBuilder.CreateIndex(
                name: "IX_Errands_CompletedById",
                table: "Errands",
                column: "CompletedById");

            migrationBuilder.CreateIndex(
                name: "IX_Errands_CreatedById",
                table: "Errands",
                column: "CreatedById");

            migrationBuilder.CreateIndex(
                name: "IX_Errands_GroupId_AssigneeId",
                table: "Errands",
                columns: new[] { "GroupId", "AssigneeId" });

            migrationBuilder.CreateIndex(
                name: "IX_Errands_GroupId_Date",
                table: "Errands",
                columns: new[] { "GroupId", "Date" });

            migrationBuilder.CreateIndex(
                name: "IX_Errands_GroupId_Status_CompletedAt",
                table: "Errands",
                columns: new[] { "GroupId", "Status", "CompletedAt" });

            migrationBuilder.CreateIndex(
                name: "IX_Errands_GroupId_Status_Date_StartTime_CreatedAt",
                table: "Errands",
                columns: new[] { "GroupId", "Status", "Date", "StartTime", "CreatedAt" });

            migrationBuilder.CreateIndex(
                name: "IX_Errands_ReminderAt_Id",
                table: "Errands",
                columns: new[] { "ReminderAt", "Id" },
                filter: "[ReminderAt] IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "IX_Errands_UncomputedReminder",
                table: "Errands",
                column: "Id",
                filter: "[Reminder] <> 'None' AND [ReminderAt] IS NULL AND [Status] = 'Open'");

            // ADR 0010: the rows of tasks and appointments become errands before their tables go
            var zoneNames = ZoneNames();
            migrationBuilder.Sql(TasksToErrands(zoneNames));
            migrationBuilder.Sql(EventsToErrands(zoneNames));
            migrationBuilder.Sql(AttachmentsToErrands);

            migrationBuilder.DropTable(
                name: "EventParticipants");

            migrationBuilder.DropTable(
                name: "TaskAttachments");

            migrationBuilder.DropTable(
                name: "Events");

            migrationBuilder.DropTable(
                name: "Tasks");
        }

        /// <inheritdoc />
        /// <remarks>Only the tables come back, empty: errands don't fit in tasks and appointments.</remarks>
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "ErrandAttachments");

            migrationBuilder.DropTable(
                name: "Errands");

            migrationBuilder.CreateTable(
                name: "Events",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    CreatedAt = table.Column<DateTime>(type: "datetime2", nullable: false),
                    CreatedById = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    EndDate = table.Column<DateOnly>(type: "date", nullable: false),
                    EndTime = table.Column<TimeOnly>(type: "time(0)", precision: 0, nullable: true),
                    GroupId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    Location = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: true),
                    Notes = table.Column<string>(type: "nvarchar(2000)", maxLength: 2000, nullable: true),
                    ReminderAt = table.Column<DateTime>(type: "datetime2", nullable: true),
                    ReminderMinutesBefore = table.Column<int>(type: "int", nullable: true),
                    ReminderScheduledFor = table.Column<DateTime>(type: "datetime2", nullable: true),
                    ReminderSentFor = table.Column<DateTime>(type: "datetime2", nullable: true),
                    StartDate = table.Column<DateOnly>(type: "date", nullable: false),
                    StartTime = table.Column<TimeOnly>(type: "time(0)", precision: 0, nullable: true),
                    Title = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "datetime2", nullable: false),
                    Version = table.Column<Guid>(type: "uniqueidentifier", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Events", x => x.Id);
                    table.ForeignKey(
                        name: "FK_Events_Groups_GroupId",
                        column: x => x.GroupId,
                        principalTable: "Groups",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_Events_Users_CreatedById",
                        column: x => x.CreatedById,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "Tasks",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    AssigneeId = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    CompletedAt = table.Column<DateTime>(type: "datetime2", nullable: true),
                    CompletedById = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "datetime2", nullable: false),
                    CreatedById = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    DayOfMonth = table.Column<int>(type: "int", nullable: true),
                    DueDate = table.Column<DateOnly>(type: "date", nullable: true),
                    DueTime = table.Column<TimeOnly>(type: "time(0)", precision: 0, nullable: true),
                    GroupId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    NextTaskId = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                    Notes = table.Column<string>(type: "nvarchar(2000)", maxLength: 2000, nullable: true),
                    Recurrence = table.Column<string>(type: "varchar(16)", unicode: false, maxLength: 16, nullable: false),
                    ReminderAt = table.Column<DateTime>(type: "datetime2", nullable: true),
                    ReminderMinutesBefore = table.Column<int>(type: "int", nullable: true),
                    ReminderScheduledFor = table.Column<DateTime>(type: "datetime2", nullable: true),
                    ReminderSentFor = table.Column<DateTime>(type: "datetime2", nullable: true),
                    Status = table.Column<string>(type: "varchar(16)", unicode: false, maxLength: 16, nullable: false),
                    Title = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "datetime2", nullable: false),
                    Version = table.Column<Guid>(type: "uniqueidentifier", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Tasks", x => x.Id);
                    table.ForeignKey(
                        name: "FK_Tasks_Groups_GroupId",
                        column: x => x.GroupId,
                        principalTable: "Groups",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_Tasks_Users_AssigneeId",
                        column: x => x.AssigneeId,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_Tasks_Users_CompletedById",
                        column: x => x.CompletedById,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_Tasks_Users_CreatedById",
                        column: x => x.CreatedById,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "EventParticipants",
                columns: table => new
                {
                    EventId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    UserId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    GroupId = table.Column<Guid>(type: "uniqueidentifier", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_EventParticipants", x => new { x.EventId, x.UserId });
                    table.ForeignKey(
                        name: "FK_EventParticipants_Events_EventId",
                        column: x => x.EventId,
                        principalTable: "Events",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_EventParticipants_Users_UserId",
                        column: x => x.UserId,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "TaskAttachments",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    ContentType = table.Column<string>(type: "nvarchar(100)", maxLength: 100, nullable: false),
                    FileName = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: false),
                    GroupId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    SizeBytes = table.Column<long>(type: "bigint", nullable: false),
                    TaskId = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    UploadedAt = table.Column<DateTime>(type: "datetime2", nullable: false),
                    UploadedById = table.Column<Guid>(type: "uniqueidentifier", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_TaskAttachments", x => x.Id);
                    table.ForeignKey(
                        name: "FK_TaskAttachments_Tasks_TaskId",
                        column: x => x.TaskId,
                        principalTable: "Tasks",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_TaskAttachments_Users_UploadedById",
                        column: x => x.UploadedById,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_EventParticipants_GroupId_UserId",
                table: "EventParticipants",
                columns: new[] { "GroupId", "UserId" });

            migrationBuilder.CreateIndex(
                name: "IX_EventParticipants_UserId",
                table: "EventParticipants",
                column: "UserId");

            migrationBuilder.CreateIndex(
                name: "IX_Events_CreatedById",
                table: "Events",
                column: "CreatedById");

            migrationBuilder.CreateIndex(
                name: "IX_Events_GroupId_StartDate_EndDate",
                table: "Events",
                columns: new[] { "GroupId", "StartDate", "EndDate" });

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

            migrationBuilder.CreateIndex(
                name: "IX_TaskAttachments_GroupId_TaskId_UploadedAt_Id",
                table: "TaskAttachments",
                columns: new[] { "GroupId", "TaskId", "UploadedAt", "Id" });

            migrationBuilder.CreateIndex(
                name: "IX_TaskAttachments_TaskId",
                table: "TaskAttachments",
                column: "TaskId");

            migrationBuilder.CreateIndex(
                name: "IX_TaskAttachments_UploadedById",
                table: "TaskAttachments",
                column: "UploadedById");

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_AssigneeId",
                table: "Tasks",
                column: "AssigneeId");

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_CompletedById",
                table: "Tasks",
                column: "CompletedById");

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_CreatedById",
                table: "Tasks",
                column: "CreatedById");

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_GroupId_AssigneeId",
                table: "Tasks",
                columns: new[] { "GroupId", "AssigneeId" });

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_GroupId_DueDate",
                table: "Tasks",
                columns: new[] { "GroupId", "DueDate" });

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_GroupId_Status_CompletedAt",
                table: "Tasks",
                columns: new[] { "GroupId", "Status", "CompletedAt" });

            migrationBuilder.CreateIndex(
                name: "IX_Tasks_GroupId_Status_DueDate_DueTime_CreatedAt",
                table: "Tasks",
                columns: new[] { "GroupId", "Status", "DueDate", "DueTime", "CreatedAt" });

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
        }
    

        // A reminder that isn't in the new list becomes the closest one that is earlier (ADR 0010), so it never rings
        // later than it did; over 2 hours, a day before, which rings later only for one that was over a day before. It needs a time, as reminders did. Its instant is left for the
        // repair of the reminders to compute (RepairRemindersHandler), and to schedule if it's still to come
        private const string Reminder = """
            CASE
                WHEN {0}.[ReminderMinutesBefore] IS NULL OR {0}.[{1}] IS NULL THEN 'None'
                WHEN {0}.[ReminderMinutesBefore] <= 0 THEN 'AtStart'
                WHEN {0}.[ReminderMinutesBefore] <= 30 THEN 'Minutes30'
                WHEN {0}.[ReminderMinutesBefore] <= 60 THEN 'Hour1'
                WHEN {0}.[ReminderMinutesBefore] <= 120 THEN 'Hours2'
                ELSE 'DayBefore'
            END
            """;

        private const string ErrandColumns = """
            [Id], [GroupId], [Title], [Category], [Notes], [AssigneeId], [Date], [StartTime], [EndTime], [Location],
            [Recurrence], [DayOfMonth], [Reminder], [ReminderAt], [ReminderScheduledFor], [ReminderSentFor], [Status],
            [CompletedAt], [CompletedById], [NextErrandId], [CreatedById], [CreatedAt], [UpdatedAt], [Version]
            """;

        // An appointment is assigned to its participant if it had exactly one, and is for everyone otherwise. It
        // keeps only its first day, and its end time only if it ended that same day, after it started. One that
        // already ended (before today in the group's time zone) is done, by nobody, so the list doesn't open with
        // every past appointment as overdue; the time zone is looked up as for tasks
        private static string EventsToErrands(string zoneNames) => $"""
            WITH [Zones] ([Iana], [Windows]) AS (SELECT [Iana], [Windows] FROM (VALUES {zoneNames}) AS v ([Iana], [Windows]))
            INSERT INTO [Errands] ({ErrandColumns})
            SELECT
                e.[Id], e.[GroupId], e.[Title], 'Event', e.[Notes],
                CASE WHEN (SELECT COUNT(*) FROM [EventParticipants] p WHERE p.[EventId] = e.[Id]) = 1
                    THEN (SELECT TOP (1) p.[UserId] FROM [EventParticipants] p WHERE p.[EventId] = e.[Id])
                END,
                e.[StartDate], e.[StartTime],
                CASE WHEN e.[StartTime] IS NOT NULL AND e.[EndDate] = e.[StartDate] AND e.[EndTime] > e.[StartTime]
                    THEN e.[EndTime]
                END,
                e.[Location], 'None', DAY(e.[StartDate]), {string.Format(Reminder, "e", "StartTime")},
                NULL, NULL, NULL,
                CASE WHEN e.[EndDate] < d.[Today] THEN 'Done' ELSE 'Open' END,
                CASE WHEN e.[EndDate] < d.[Today] THEN SYSUTCDATETIME() END,
                NULL, NULL, e.[CreatedById], e.[CreatedAt], e.[UpdatedAt], NEWID()
            FROM [Events] e
            JOIN [Groups] g ON g.[Id] = e.[GroupId]
            LEFT JOIN [Zones] z ON z.[Iana] = g.[TimeZone]
            LEFT JOIN sys.time_zone_info i ON i.[name] = z.[Windows]
            CROSS APPLY (SELECT CAST((SYSUTCDATETIME() AT TIME ZONE 'UTC') AT TIME ZONE COALESCE(i.[name], 'UTC') AS date)
                AS [Today]) d;
            """;

        // Same IDs and blob names: only the errand they point to changes name
        private const string AttachmentsToErrands = """
            INSERT INTO [ErrandAttachments]
                ([Id], [GroupId], [ErrandId], [FileName], [ContentType], [SizeBytes], [UploadedById], [UploadedAt])
            SELECT [Id], [GroupId], [TaskId], [FileName], [ContentType], [SizeBytes], [UploadedById], [UploadedAt]
            FROM [TaskAttachments];
            """;

        // A task keeps its assignee, its date and its time as the start; one with no date gets the day it was created
        // in the group's time zone. SQL Server's AT TIME ZONE only knows Windows names, so the groups' IANA names are
        // looked up in zoneNames; a zone it doesn't know falls back to the UTC date
        private static string TasksToErrands(string zoneNames) => $"""
            WITH [Zones] ([Iana], [Windows]) AS (SELECT [Iana], [Windows] FROM (VALUES {zoneNames}) AS v ([Iana], [Windows]))
            INSERT INTO [Errands] ({ErrandColumns})
            SELECT
                t.[Id], t.[GroupId], t.[Title], 'Other', t.[Notes], t.[AssigneeId], d.[Date], t.[DueTime], NULL, NULL,
                t.[Recurrence], COALESCE(t.[DayOfMonth], DAY(d.[Date])), {string.Format(Reminder, "t", "DueTime")},
                NULL, NULL, NULL, t.[Status], t.[CompletedAt], t.[CompletedById], t.[NextTaskId], t.[CreatedById],
                t.[CreatedAt], t.[UpdatedAt], NEWID()
            FROM [Tasks] t
            JOIN [Groups] g ON g.[Id] = t.[GroupId]
            LEFT JOIN [Zones] z ON z.[Iana] = g.[TimeZone]
            LEFT JOIN sys.time_zone_info i ON i.[name] = z.[Windows]
            CROSS APPLY (SELECT COALESCE(
                t.[DueDate],
                CAST((t.[CreatedAt] AT TIME ZONE 'UTC') AT TIME ZONE COALESCE(i.[name], 'UTC') AS date)) AS [Date]) d;
            """;

        /// <summary>Every IANA zone this machine knows, with its Windows name, as rows of a <c>VALUES</c>.</summary>
        private static string ZoneNames()
        {
            var names = new SortedDictionary<string, string>(StringComparer.Ordinal);
            foreach (var zone in TimeZoneInfo.GetSystemTimeZones())
            {
                if (zone.HasIanaId && TimeZoneInfo.TryConvertIanaIdToWindowsId(zone.Id, out var windows))
                {
                    names[zone.Id] = windows;
                }
                else if (!zone.HasIanaId && TimeZoneInfo.TryConvertWindowsIdToIanaId(zone.Id, out var iana))
                {
                    names[iana] = zone.Id;
                }
            }

            // Never empty: without ICU there are no names, and every task with no date gets its UTC date
            names.TryAdd("UTC", "UTC");
            return string.Join(
                ",\n",
                names.Select(n => $"(N'{n.Key.Replace("'", "''", StringComparison.Ordinal)}', "
                    + $"N'{n.Value.Replace("'", "''", StringComparison.Ordinal)}')"));
        }
    }
}
