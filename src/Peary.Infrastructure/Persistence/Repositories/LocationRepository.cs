using Microsoft.EntityFrameworkCore;
using Peary.Application.Locations;
using Peary.Domain.Locations;

namespace Peary.Infrastructure.Persistence.Repositories;

internal sealed class LocationRepository(PearyDbContext db) : ILocationRepository
{
    public Task<UserLocation?> GetAsync(Guid userId, CancellationToken cancellationToken) =>
        db.UserLocations.FirstOrDefaultAsync(l => l.UserId == userId, cancellationToken);

    public void Add(UserLocation location) => db.UserLocations.Add(location);

    public Task<bool> SharesWithAnyGroupAsync(Guid userId, CancellationToken cancellationToken) =>
        db.GroupMembers.AnyAsync(m => m.UserId == userId && m.SharesLocation, cancellationToken);

    // One DELETE ... WHERE NOT EXISTS: no read in between for a share turned on meanwhile to slip past
    public async Task<bool> DeleteIfSharedWithNoGroupAsync(Guid userId, CancellationToken cancellationToken) =>
        await db.UserLocations
            .Where(l => l.UserId == userId
                && !db.GroupMembers.Any(m => m.UserId == userId && m.SharesLocation))
            .ExecuteDeleteAsync(cancellationToken) > 0;

    public Task DeleteAsync(Guid userId, CancellationToken cancellationToken) =>
        db.UserLocations.Where(l => l.UserId == userId).ExecuteDeleteAsync(cancellationToken);

    public async Task<IReadOnlyList<UserLocation>> ListSharedWithGroupAsync(
        Guid groupId, DateTime capturedSince, CancellationToken cancellationToken) =>
        // From the group's memberships that share (ADR 0011): a position is only reached through one of them
        await (
                from member in db.GroupMembers
                where member.GroupId == groupId && member.SharesLocation
                join location in db.UserLocations on member.UserId equals location.UserId
                where location.CapturedAt >= capturedSince
                select location)
            .AsNoTracking()
            .ToListAsync(cancellationToken);

    public Task<int> DeleteCapturedBeforeAsync(DateTime cutoff, CancellationToken cancellationToken) =>
        db.UserLocations.Where(l => l.CapturedAt < cutoff).ExecuteDeleteAsync(cancellationToken);
}
