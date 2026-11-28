using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Application.Users;
using Peary.Domain.Devices;

namespace Peary.Application.Devices;

public sealed record RegisterDeviceRequest(string? Platform, string? PushToken);

/// <summary><c>PUT /api/me/devices/{installationId}</c>: stores or replaces this phone's push token.</summary>
public sealed class RegisterDeviceHandler(
    CurrentUserProvisioner provisioner, IDeviceRepository devices, IUnitOfWork unitOfWork, TimeProvider time)
{
    public async Task HandleAsync(Guid installationId, RegisterDeviceRequest request, CancellationToken cancellationToken)
    {
        var platform = ParsePlatform(request.Platform);
        new Validation()
            .Check(installationId != Guid.Empty, "installationId", "The installation id must be a non-empty UUID.")
            .Check(platform is not null, "platform", "The platform must be 'android' or 'ios'.")
            .Check(!string.IsNullOrWhiteSpace(request.PushToken), "pushToken", "The push token is required.")
            .Check((request.PushToken?.Length ?? 0) <= Device.PushTokenMaxLength, "pushToken",
                $"The push token has at most {Device.PushTokenMaxLength} characters.")
            .ThrowIfInvalid();

        var me = await provisioner.EnsureAsync(cancellationToken);
        var now = time.UtcNow();
        var device = await devices.GetAsync(installationId, cancellationToken);
        if (device is null)
        {
            devices.Add(Device.Register(installationId, me.Id, platform!.Value, request.PushToken!, now));
        }
        else
        {
            device.Update(me.Id, platform!.Value, request.PushToken!, now);
        }

        await unitOfWork.SaveChangesAsync(cancellationToken);
    }

    private static DevicePlatform? ParsePlatform(string? platform) => platform switch
    {
        "android" => DevicePlatform.Android,
        "ios" => DevicePlatform.Ios,
        _ => null,
    };
}

/// <summary>
/// <c>DELETE /api/me/devices/{installationId}</c>: on sign-out. Succeeds also when there is nothing to delete, and
/// never touches an installation that now belongs to someone else.
/// </summary>
public sealed class UnregisterDeviceHandler(ICurrentUser currentUser, IDeviceRepository devices, IUnitOfWork unitOfWork)
{
    public async Task HandleAsync(Guid installationId, CancellationToken cancellationToken)
    {
        var device = await devices.GetAsync(installationId, cancellationToken);
        if (device is null || device.UserId != currentUser.ObjectId)
        {
            return;
        }

        devices.Remove(device);
        await unitOfWork.SaveChangesAsync(cancellationToken);
    }
}
