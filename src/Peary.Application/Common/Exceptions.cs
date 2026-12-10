namespace Peary.Application.Common;

/// <summary>The resource doesn't exist, or the caller may not know it exists. The API answers 404.</summary>
public sealed class NotFoundException(string message) : Exception(message);

/// <summary>
/// The caller's account was deleted and their token is still valid (ADR 0007): the user isn't created again. The API
/// answers 401, so the app signs out.
/// </summary>
public sealed class AccountDeletedException() : Exception("This account was deleted.");

/// <summary>A member tried something only an admin can do. The API answers 403.</summary>
public sealed class ForbiddenException(string message) : Exception(message);

/// <summary>The uploaded file exceeds the size limit. The API answers 413.</summary>
public sealed class PayloadTooLargeException(string message) : Exception(message);

/// <summary>
/// Another request changed the same data first and retrying didn't help. The API answers 409 with the message as
/// <c>detail</c>, in Spanish, like a broken business rule.
/// </summary>
public sealed class ConflictException(string message, Exception innerException) : Exception(message, innerException);

/// <summary>
/// A save lost a race with another request: a row it relied on changed in between (optimistic concurrency), or it
/// inserted a key that another request had just inserted. Thrown by <see cref="IUnitOfWork"/>; see
/// <see cref="ConflictRetry"/>.
/// </summary>
public sealed class SaveConflictException(string message, Exception innerException) : Exception(message, innerException);

/// <summary>The request is malformed. The API answers 400 with an <c>errors</c> object (field → messages).</summary>
public sealed class ValidationException(IReadOnlyDictionary<string, string[]> errors)
    : Exception("One or more validation errors occurred.")
{
    public ValidationException(string field, string message)
        : this(new Dictionary<string, string[]> { [field] = [message] })
    {
    }

    public IReadOnlyDictionary<string, string[]> Errors { get; } = errors;
}

/// <summary>Collects every validation error of a request before failing, so the app sees them all at once.</summary>
internal sealed class Validation
{
    private readonly Dictionary<string, List<string>> _errors = [];

    public Validation Check(bool valid, string field, string message)
    {
        if (!valid)
        {
            if (!_errors.TryGetValue(field, out var messages))
            {
                _errors[field] = messages = [];
            }

            messages.Add(message);
        }

        return this;
    }

    /// <summary>As <see cref="Check"/>, returning whether it was valid, to check further rules only when it was.</summary>
    public bool Passes(bool valid, string field, string message)
    {
        Check(valid, field, message);
        return valid;
    }

    public void ThrowIfInvalid()
    {
        if (_errors.Count > 0)
        {
            throw new ValidationException(_errors.ToDictionary(e => e.Key, e => e.Value.ToArray()));
        }
    }
}
