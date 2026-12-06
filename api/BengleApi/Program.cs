using Azure.Identity;
using BengleApi.HealthChecks;
using BengleApi.Repositories;
using BengleApi.Services;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Microsoft.Azure.Cosmos;

namespace BengleApi;

public class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);

        builder.Services.AddSingleton(CreateCosmosClient(builder.Configuration));

        // Add logging
        builder.Services.AddLogging(loggingBuilder =>
        {
            loggingBuilder.AddConsole();
            loggingBuilder.AddDebug();
        });

        builder.Services.AddMemoryCache();

        // Container Apps' ingress terminates TLS and forwards plain HTTP to the
        // container, so without this the app sees every request as http:// coming from
        // the ingress's internal address. Honoring X-Forwarded-* restores the real
        // client IP and scheme, which is what makes request logs meaningful.
        builder.Services.Configure<ForwardedHeadersOptions>(options =>
        {
            options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;

            // ASP.NET Core only trusts forwarded headers from proxies on an allowlist,
            // and defaults to localhost only. The ingress sits on a dynamically assigned
            // address inside the managed environment, so it can never be enumerated here.
            // Clearing the allowlist is safe specifically because the container has no
            // route from the internet except through that ingress -- this would be unsafe
            // on a directly reachable host.
            options.KnownIPNetworks.Clear();
            options.KnownProxies.Clear();
        });

        // The "ready" tag is what separates the two endpoints mapped below.
        //
        // The explicit timeout matters more than it looks. Token acquisition and the
        // Cosmos call can hang rather than fail -- locally, ManagedIdentityCredential
        // stalls for minutes probing an IMDS endpoint that is not there. Without a
        // bound, /readyz hangs instead of answering, and a probe that never gets a
        // response is far harder to diagnose than one that returns a clean 503.
        builder.Services.AddHealthChecks()
            .AddCheck<CosmosHealthCheck>(
                "cosmos",
                failureStatus: HealthStatus.Unhealthy,
                tags: ["ready"],
                timeout: TimeSpan.FromSeconds(5));

        // Add custom repositories to the container
        builder.Services.AddScoped<IPlayerRepository, PlayerRepository>();

        // Add custom services to the container
        builder.Services.AddScoped<IPlayerService, PlayerService>();

        // Add services to the container
        builder.Services.AddControllers();
        builder.Services.AddEndpointsApiExplorer();
        builder.Services.AddSwaggerGen();

        // Add CORS policy
        var allowedOrigins = builder.Configuration["Cors:AllowedOrigins"]
            ?.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            ?? ["http://localhost:3000"];

        builder.Services.AddCors(options =>
        {
            options.AddPolicy("AllowConfiguredOrigins", policy => policy
                .WithOrigins(allowedOrigins)
                .AllowAnyMethod()
                .AllowAnyHeader());
        });

        var app = builder.Build();

        // Must run before anything that inspects the scheme or client IP, so it comes
        // first in the pipeline.
        app.UseForwardedHeaders();

        // Use CORS policy
        app.UseCors("AllowConfiguredOrigins");

        // Configure the HTTP request pipeline
        if (app.Environment.IsDevelopment())
        {
            app.UseSwagger();
            app.UseSwaggerUI();
        }

        // UseHttpsRedirection is deliberately absent. The Container Apps ingress is
        // configured with allow_insecure_connections = false, so it already redirects
        // HTTP to HTTPS at the edge before a request ever reaches this process.
        // Redirecting again in-app is redundant and, behind a TLS-terminating proxy,
        // is the classic cause of redirect loops.

        app.UseAuthorization();

        // Liveness: deliberately shallow. Predicate = _ => false runs NO registered
        // checks and returns 200 whenever the process is able to serve a request.
        //
        // This has to stay shallow. A liveness probe that depended on Cosmos would
        // restart the container every time Cosmos had a blip -- turning a transient
        // downstream problem into a crash loop that cannot possibly fix it.
        app.MapHealthChecks("/healthz", new HealthCheckOptions
        {
            Predicate = _ => false
        });

        // Readiness: runs the Cosmos check, so this reports 503 until the app can
        // genuinely serve data.
        //
        // In the Container Apps config this backs the STARTUP probe, not the steady
        // state readiness probe. With max_replicas = 1, a readiness probe that depends
        // on Cosmos would pull the only replica out of rotation during a downstream
        // blip and turn degraded service into a total outage. Gating initial traffic on
        // it is valuable; gating ongoing traffic on it is a self-inflicted outage.
        app.MapHealthChecks("/readyz", new HealthCheckOptions
        {
            Predicate = check => check.Tags.Contains("ready")
        });

        app.MapControllers();

        app.Run();
    }

    private static CosmosClient CreateCosmosClient(IConfiguration configuration)
    {
        var endpoint = configuration["Cosmos:Endpoint"]
            ?? throw new InvalidOperationException("Cosmos:Endpoint configuration is required.");

        var clientOptions = new CosmosClientOptions
        {
            SerializerOptions = new CosmosSerializationOptions
            {
                PropertyNamingPolicy = CosmosPropertyNamingPolicy.CamelCase
            }
        };

        var key = configuration["Cosmos:Key"];
        if (!string.IsNullOrEmpty(key))
        {
            // Local dev only — the deployed Container App authenticates via managed identity instead.
            return new CosmosClient(endpoint, key, clientOptions);
        }

        // ManagedIdentityCredential (not the broader DefaultAzureCredential chain) avoids
        // probing unused credential types on every cold start, since this app scales to zero.
        return new CosmosClient(endpoint, new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned), clientOptions);
    }
}
