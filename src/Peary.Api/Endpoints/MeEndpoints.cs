using Peary.Application.Devices;
using Peary.Application.Users;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Me".</summary>
internal static class MeEndpoints
{
    public static IEndpointRouteBuilder MapMeEndpoints(this IEndpointRouteBuilder app)
    {
        var me = app.MapGroup("/api/me").WithTags("Me");

        me.MapGet("/", (GetMeHandler handler, CancellationToken ct) => handler.HandleAsync(ct));

        me.MapPut("/devices/{installationId:guid}", async (
            Guid installationId, RegisterDeviceRequest request, RegisterDeviceHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(installationId, request, ct);
            return TypedResults.NoContent();
        });

        me.MapDelete("/devices/{installationId:guid}", async (
            Guid installationId, UnregisterDeviceHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(installationId, ct);
            return TypedResults.NoContent();
        });

        return app;
    }
}
