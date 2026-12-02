using Microsoft.Extensions.Logging.Abstractions;
using Peary.Application.Attachments;
using Peary.Application.Common;
using Peary.Application.Groups;
using Peary.Domain.Common;
using Peary.Domain.Groups;
using Peary.Domain.Tasks;

namespace Peary.UnitTests.Application;

/// <summary>
/// Uploads to the same task at once: each save changes the task's version (the limit of 10 depends on it), so only one
/// of them wins each round. Reproduced here without relying on timing.
/// </summary>
public class UploadAttachmentTests
{
    private static readonly DateTime Now = new(2026, 12, 2, 10, 0, 0, DateTimeKind.Utc);
    private static readonly byte[] Pdf = "%PDF-1.7\n%%EOF\n"u8.ToArray();

    private readonly FakeStore _store = new();
    private readonly FakeAttachments _attachments = new();
    private readonly FakeCurrentUser _caller = new();
    private readonly GroupContext _context = new();

    [Fact]
    public async Task LosingToEveryOtherUploadThatFits_StillSaves()
    {
        var task = await TaskOfANewGroupAsync();
        _attachments.RivalsToSaveFirst = TaskAttachment.MaxPerTask - 1;

        await UploadAsync(task);

        Assert.Equal(TaskAttachment.MaxPerTask, _attachments.Saved.Count);
        Assert.Single(_attachments.Blobs);
    }

    [Fact]
    public async Task LosingUntilTheTaskIsFull_SaysSo_AndRemovesTheFile()
    {
        var task = await TaskOfANewGroupAsync();
        _attachments.RivalsToSaveFirst = TaskAttachment.MaxPerTask;

        var error = await Assert.ThrowsAsync<DomainException>(() => UploadAsync(task));

        Assert.Equal("La tarea ya tiene el máximo de 10 adjuntos.", error.Message);
        Assert.Empty(_attachments.Blobs);
    }

    // Such as a connection lost after storage had taken the whole file
    [Fact]
    public async Task AFailedUpload_RemovesWhatReachedStorage()
    {
        var task = await TaskOfANewGroupAsync();
        _attachments.FailUploadAfterStoring = new IOException("Connection reset.");

        await Assert.ThrowsAsync<IOException>(() => UploadAsync(task));

        Assert.Empty(_attachments.Blobs);
        Assert.Empty(_attachments.Saved);
    }

    [Fact]
    public async Task AFailedSave_RemovesTheFile()
    {
        var task = await TaskOfANewGroupAsync();
        _attachments.FailSave = new TimeoutException("The database didn't answer.");

        await Assert.ThrowsAsync<TimeoutException>(() => UploadAsync(task));

        Assert.Empty(_attachments.Blobs);
    }

    // Only something else changing the task over and over gets this far, such as edits
    [Fact]
    public async Task LosingEveryTry_IsTheSameConflictAsAnywhereElse_AndRemovesTheFile()
    {
        var task = await TaskOfANewGroupAsync();
        _attachments.FailSave = new SaveConflictException("The task changed.", new InvalidOperationException());

        var error = await Assert.ThrowsAsync<ConflictException>(() => UploadAsync(task));

        Assert.Equal(ConflictRetry.Detail, error.Message);
        Assert.Empty(_attachments.Blobs);
    }

    private async Task<TaskItem> TaskOfANewGroupAsync()
    {
        var group = Group.Create("Casa", "Europe/Madrid", _caller.ObjectId, Now);
        _store.Groups.Add(group);
        await new GroupAccess(_caller, _store, _context).EnterAsync(group.Id, adminOnly: false, default);
        var task = TaskItem.Create(
            group.Id,
            new TaskDetails("Recibos", null, null, null, null, TaskRecurrence.None, null),
            _caller.ObjectId,
            Now);
        _store.Tasks.Add(task);
        return task;
    }

    private Task<AttachmentResponse> UploadAsync(TaskItem task) =>
        new UploadAttachmentHandler(
                _context,
                _store,
                _attachments,
                _attachments,
                _store,
                _attachments,
                new FixedTime(Now),
                NullLogger<UploadAttachmentHandler>.Instance)
            .HandleAsync(task.Id, "recibo.pdf", new MemoryStream(Pdf), default);

    /// <summary>The attachments' rows and files, with other requests that save theirs just before this one does.</summary>
    private sealed class FakeAttachments : IAttachmentRepository, IAttachmentStorage, IUnitOfWork
    {
        private readonly List<TaskAttachment> _pending = [];

        public List<TaskAttachment> Saved { get; } = [];

        public HashSet<string> Blobs { get; } = [];

        public int RivalsToSaveFirst { get; set; }

        public Exception? FailUploadAfterStoring { get; set; }

        public Exception? FailSave { get; set; }

        public Task SaveChangesAsync(CancellationToken cancellationToken)
        {
            if (FailSave is not null)
            {
                throw FailSave;
            }

            if (RivalsToSaveFirst > 0)
            {
                RivalsToSaveFirst--;
                var mine = _pending[0];
                Saved.Add(TaskAttachment.Create(
                    Guid.NewGuid(), mine.GroupId, mine.TaskId, "otro.pdf", "application/pdf", 1, mine.UploadedById!.Value, Now));
                throw new SaveConflictException("The task changed.", new InvalidOperationException());
            }

            Saved.AddRange(_pending);
            _pending.Clear();
            return Task.CompletedTask;
        }

        public void DiscardChanges() => _pending.Clear();

        public Task ExecuteInTransactionAsync(Func<CancellationToken, Task> work, CancellationToken cancellationToken) =>
            work(cancellationToken);

        public void Add(TaskAttachment attachment) => _pending.Add(attachment);

        public void Remove(TaskAttachment attachment) => Saved.Remove(attachment);

        public Task<int> CountForTaskAsync(Guid groupId, Guid taskId, CancellationToken cancellationToken) =>
            Task.FromResult(Saved.Count(a => a.GroupId == groupId && a.TaskId == taskId));

        public Task<IReadOnlyList<TaskAttachment>> ListForTaskAsync(
            Guid groupId, Guid taskId, CancellationToken cancellationToken) => throw new NotSupportedException();

        public Task<TaskAttachment?> FindAsync(
            Guid groupId, Guid taskId, Guid attachmentId, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public Task<IReadOnlyDictionary<Guid, int>> CountByTaskIdsAsync(
            Guid groupId, IReadOnlyCollection<Guid> taskIds, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public Task<IReadOnlySet<Guid>> FindExistingIdsAsync(
            IReadOnlyCollection<Guid> attachmentIds, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public async Task UploadAsync(
            string blobName, Stream content, string contentType, CancellationToken cancellationToken)
        {
            await content.CopyToAsync(Stream.Null, cancellationToken);
            Blobs.Add(blobName);
            if (FailUploadAfterStoring is not null)
            {
                throw FailUploadAfterStoring;
            }
        }

        public Task DeleteIfExistsAsync(string blobName, CancellationToken cancellationToken)
        {
            Blobs.Remove(blobName);
            return Task.CompletedTask;
        }

        public Task<Stream?> OpenReadAsync(string blobName, CancellationToken cancellationToken) =>
            throw new NotSupportedException();

        public IAsyncEnumerable<string> ListBlobsOlderThanAsync(DateTime cutoffUtc, CancellationToken cancellationToken) =>
            throw new NotSupportedException();
    }
}
