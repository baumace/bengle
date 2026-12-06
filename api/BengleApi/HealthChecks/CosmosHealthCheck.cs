using Microsoft.Azure.Cosmos;
using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace BengleApi.HealthChecks;

/// <summary>
/// Readiness check confirming the API can actually reach its Cosmos container.
/// Reported at /readyz, not /healthz -- see Program.cs for why that split matters.
/// </summary>
public class CosmosHealthCheck : IHealthCheck
{
    private const string DatabaseId = "bengle";
    private const string ContainerId = "players";

    // Bounds how long the check will wait before reporting unhealthy. Kept below the
    // Container Apps probe timeout so the probe sees a real 503 rather than a dropped
    // connection, which is much easier to read in logs.
    private static readonly TimeSpan CheckTimeout = TimeSpan.FromSeconds(3);

    private readonly CosmosClient _cosmosClient;
    private readonly ILogger<CosmosHealthCheck> _logger;

    public CosmosHealthCheck(CosmosClient cosmosClient, ILogger<CosmosHealthCheck> logger)
    {
        _cosmosClient = cosmosClient ?? throw new ArgumentNullException(nameof(cosmosClient));
        _logger = logger ?? throw new ArgumentNullException(nameof(logger));
    }

    public async Task<HealthCheckResult> CheckHealthAsync(
        HealthCheckContext context,
        CancellationToken cancellationToken = default)
    {
        using var timeoutSource = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeoutSource.CancelAfter(CheckTimeout);

        try
        {
            var container = _cosmosClient.GetContainer(DatabaseId, ContainerId);

            // ReadContainerAsync is a metadata read, so it consumes no request units.
            // It still exercises the whole failure surface that actually breaks this
            // app in practice: endpoint reachability, acquiring a managed-identity
            // token, and the Cosmos data-plane role assignment granting readMetadata
            // on this container. Querying documents instead would cost RUs on every
            // poll without testing anything more useful.
            var read = container.ReadContainerAsync(cancellationToken: timeoutSource.Token);

            // Raced against a timer rather than relying on the token alone. Passing a
            // CancellationToken is only a request -- Azure.Identity's managed-identity
            // flow does not honor it while probing the IMDS endpoint, so awaiting the
            // call directly can hang well past the timeout. Racing it guarantees this
            // method returns on time no matter how the SDK behaves underneath.
            var finished = await Task.WhenAny(read, Task.Delay(CheckTimeout, CancellationToken.None));

            if (finished != read)
            {
                // The abandoned read keeps running to completion in the background. That
                // is acceptable for a health probe: it holds no request-scoped state and
                // the next poll starts a fresh attempt.
                _logger.LogWarning(
                    "Cosmos readiness check timed out after {Timeout}s", CheckTimeout.TotalSeconds);
                return HealthCheckResult.Unhealthy(
                    $"Cosmos container did not respond within {CheckTimeout.TotalSeconds}s.");
            }

            // Already complete; awaited to surface any exception it faulted with.
            await read;

            return HealthCheckResult.Healthy("Cosmos container reachable.");
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Cosmos readiness check failed");
            return HealthCheckResult.Unhealthy("Cosmos container unreachable.", ex);
        }
    }
}
