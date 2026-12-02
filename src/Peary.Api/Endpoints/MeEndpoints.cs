using Peary.Application.Devices;
using Peary.Application.Users;

namespace Peary.Api.Endpoints;

/// <summary>docs/api.md, "Me".</summary>
internal static class MeEndpoints
{
    public static IEndpointRouteBuilder MapMeEndpoints(this IEndpointRouteBuilder api)
    {
        var me = api.MapGroup("/me").WithTags("Me");

        me.MapGet("", (GetMeHandler handler, CancellationToken ct) => handler.HandleAsync(ct));

        // The caller's account, for good (ADR 0007). No provisioning: an account that is already gone stays gone
        me.MapDelete("", async (DeleteAccountHandler handler, CancellationToken ct) =>
        {
            await handler.HandleAsync(ct);
            return TypedResults.NoContent();
        });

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

        return api;
    }
}
