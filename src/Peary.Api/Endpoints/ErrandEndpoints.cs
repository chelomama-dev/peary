using Peary.Application.Tasks;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Tasks". Every member can do everything with the group's tasks (ADR 0002).</summary>
internal static class TaskEndpoints
{
    /// <param name="group">The <c>/api/groups/{groupId}</c> route group, which already checks membership.</param>
    public static IEndpointRouteBuilder MapTaskEndpoints(this IEndpointRouteBuilder api, RouteGroupBuilder group)
    {
        var tasks = group.MapGroup("/tasks").WithTags("Tasks");

        tasks.MapGet("", ([AsParameters] ListTasksRequest request, ListTasksHandler handler, CancellationToken ct) =>
            handler.HandleAsync(request, ct));

        tasks.MapPost("", async (Guid groupId, CreateTaskRequest request, CreateTaskHandler handler, CancellationToken ct) =>
        {
            var created = await handler.HandleAsync(request, ct);
            return TypedResults.Created($"/api/groups/{groupId}/tasks/{created.TaskId}", created);
        });

        tasks.MapGet("/{taskId:guid}", (Guid taskId, GetTaskHandler handler, CancellationToken ct) =>
            handler.HandleAsync(taskId, ct));

        tasks.MapPatch("/{taskId:guid}", (
                Guid taskId, ChangeTaskRequest request, ChangeTaskHandler handler, CancellationToken ct) =>
            handler.HandleAsync(taskId, request, ct));

        tasks.MapDelete("/{taskId:guid}", async (Guid taskId, DeleteTaskHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(taskId, ct);
            return TypedResults.NoContent();
        });

        tasks.MapPost("/{taskId:guid}/complete", (Guid taskId, CompleteTaskHandler handler, CancellationToken ct) =>
            handler.HandleAsync(taskId, ct));

        tasks.MapPost("/{taskId:guid}/reopen", (Guid taskId, ReopenTaskHandler handler, CancellationToken ct) =>
            handler.HandleAsync(taskId, ct));

        return api;
    }
}
