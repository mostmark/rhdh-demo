# ${{values.component_id}}

${{values.description}}

A REST API built with **.NET 10 (ASP.NET Core minimal API, C#)**. It manages *items* (`id`, `name`, `description`), kept in
memory, so they are gone after a restart. The contract is in `openapi.yaml`;
Developer Hub shows it on the API's *Definition* tab.

| Method | Path | |
|---|---|---|
| `GET` | `/api/items` | list all items |
| `POST` | `/api/items` | create an item: `{"name": "Pen", "description": "Blue"}` → 201 |
| `GET` | `/api/items/{id}` | one item, or 404 |
| `PUT` | `/api/items/{id}` | replace an item, or 404 |
| `DELETE` | `/api/items/{id}` | delete an item → 204, or 404 |
| `GET` | `/health` | health |

ASP.NET Core also serves the generated OpenAPI document at `/openapi/v1.json`.
The Dev Spaces workspace has two containers: `tools` (editor, terminals, git; its own `dotnet`
is .NET 8) and `dotnet` (Red Hat's .NET 10 SDK image `ubi9/dotnet-100`), where the build and
run tasks run. For `dotnet` commands of your own, open a terminal in that container
(*Terminal → Open a Terminal in a specific container → dotnet*).

## In OpenShift Dev Spaces

Open the workspace from the component's *OpenShift Dev Spaces* link in Developer Hub, or
[here](https://devspaces.__APPS_DOMAIN__/#https://gitlab.__APPS_DOMAIN__/development/${{values.component_id}}). Then
*Terminal → Run Task… → devfile* and pick **2. Run the API**. Dev Spaces offers to open the
endpoint `api` (port 8080) in the browser; it opens on `/api/items`. Try it from a second
terminal:

```shell
curl -s localhost:8080/api/items
curl -s -X POST localhost:8080/api/items -H 'Content-Type: application/json' -d '{"name":"Pen"}'
```

## Commands

| What | Command |
|---|---|
| Build | `dotnet build` |
| Run (port 8080) | `dotnet run` |

