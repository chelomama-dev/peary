using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;
using Peary.Api.Common;
using Peary.Api.Endpoints;
using Peary.Application;
using Peary.Infrastructure;
using Peary.Infrastructure.Persistence;

var builder = WebApplication.CreateBuilder(args);

builder.AddServiceDefaults();
builder.AddInfrastructure();
builder.Services.AddApplication();

builder.Services.AddProblemDetails();
// .NET 10: validates DataAnnotations on endpoint parameters and returns a 400 ValidationProblem
builder.Services.AddValidation();
builder.Services.AddExceptionHandler<ProblemExceptionHandler>();

// Entra External ID tokens on every endpoint by default; a made-up user in local development (see Authentication)
builder.AddPearyAuthentication();

// Per user, so behind authentication: the map tiles (ADR 0012)
builder.AddMapsRateLimit();

// In Azure, TLS terminates at the Container Apps ingress, which forwards plain HTTP plus X-Forwarded-* headers.
// Without this the app would think every request is HTTP and log the ingress IP instead of the client's.
builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    // The ingress IPs are not known in advance
    options.KnownIPNetworks.Clear();
    options.KnownProxies.Clear();
});

builder.Services.AddOpenApi(options => options.AddSchemaTransformer<OptionalSchemaTransformer>());

var app = builder.Build();

// First, so everything after it sees the original scheme and client IP
app.UseForwardedHeaders();

app.UseExceptionHandler();
app.UseStatusCodePages();

app.UseAuthentication();
app.UseAuthorization();
app.UseRateLimiter();

app.MapDefaultEndpoints();

// Every API endpoint: a request that loses a race on a save runs again once, then answers 409 (ConflictRetry)
var api = app.MapGroup("/api").AddEndpointFilter<ConflictRetryFilter>();
// Every group-scoped endpoint is mapped under this group, so none can skip the membership check (ADR 0002)
var group = api.MapGroup("/groups/{groupId:guid}").ForMembers();

api.MapMeEndpoints();
api.MapGroupEndpoints(group);
api.MapInvitationEndpoints(group);
api.MapErrandEndpoints(group);
api.MapAttachmentEndpoints(group);
api.MapShiftEndpoints(group);
api.MapLocationEndpoints(group);
api.MapMapEndpoints();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi().AllowAnonymous();

    // Dev only: in Azure, migrations run from the pipeline as a bundle
    await using var scope = app.Services.CreateAsyncScope();
    await scope.ServiceProvider.GetRequiredService<PearyDbContext>().Database.MigrateAsync();
}

await app.RunAsync();

/// <summary>Visible to the API tests' WebApplicationFactory.</summary>
public partial class Program;
