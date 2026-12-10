using Peary.Application.Abstractions;
using Peary.Application.Common;
using Peary.Domain.Users;

namespace Peary.Application.Users;

/// <summary>
/// The signed-in user's row: created the first time they reach an endpoint that needs it, with the name and email
/// of the token copied in (ADR 0001), unless the account was deleted (ADR 0007). Saving is up to the caller.
/// </summary>
public sealed class CurrentUserProvisioner(
    ICurrentUser currentUser, IUserRepository users, IAccountRepository accounts, TimeProvider time)
{
    /// <exception cref="AccountDeletedException">The caller's account was deleted.</exception>
    public async Task<User> EnsureAsync(CancellationToken cancellationToken)
    {
        var user = await users.GetAsync(currentUser.ObjectId, cancellationToken);
        if (user is null)
        {
            // Only when the row is missing, so the usual call costs no extra query
            if (await accounts.IsDeletedAccountAsync(currentUser.ObjectId, cancellationToken))
            {
                throw new AccountDeletedException();
            }

            user = User.Create(currentUser.ObjectId, currentUser.Name, currentUser.Email, time.UtcNow());
            users.Add(user);
        }
        else
        {
            user.UpdateProfile(currentUser.Name, currentUser.Email);
        }

        return user;
    }
}
