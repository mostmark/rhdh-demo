using System.Collections.Concurrent;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddOpenApi();          // generated definition at /openapi/v1.json
builder.Services.AddHealthChecks();

var app = builder.Build();
app.MapOpenApi();
app.MapHealthChecks("/health");

// Items are kept in memory (they are gone after a restart).
var items = new ConcurrentDictionary<long, Item>();
long nextId = 0;
Item Add(NewItem n)
{
    var item = new Item(Interlocked.Increment(ref nextId), n.Name, n.Description);
    items[item.Id] = item;
    return item;
}
Add(new NewItem("Coffee mug", "White, 300 ml"));
Add(new NewItem("Notebook", "A5, dotted"));

var api = app.MapGroup("/api/items").WithTags("items");

api.MapGet("/", () => items.Values.OrderBy(i => i.Id));

api.MapGet("/{id:long}", (long id) =>
    items.TryGetValue(id, out var item) ? Results.Ok(item) : Results.NotFound());

// name is required, 1 to 100 characters
IResult? Invalid(NewItem? n) =>
    n is null || string.IsNullOrWhiteSpace(n.Name) || n.Name.Length > 100
        ? Results.ValidationProblem(new Dictionary<string, string[]>
            { ["name"] = ["name is required (1-100 characters)"] })
        : null;

api.MapPost("/", (NewItem n) =>
{
    if (Invalid(n) is { } problem) return problem;
    var item = Add(n);
    return Results.Created($"/api/items/{item.Id}", item);
});

api.MapPut("/{id:long}", (long id, NewItem n) =>
{
    if (!items.ContainsKey(id)) return Results.NotFound();
    if (Invalid(n) is { } problem) return problem;
    var item = new Item(id, n.Name, n.Description);
    items[id] = item;
    return Results.Ok(item);
});

api.MapDelete("/{id:long}", (long id) =>
    items.TryRemove(id, out _) ? Results.NoContent() : Results.NotFound());

app.Run();

/// <summary>An item as stored; <c>Id</c> is set by the server.</summary>
record Item(long Id, string Name, string? Description);

/// <summary>What a client sends to create or replace an item.</summary>
record NewItem(string Name, string? Description);
