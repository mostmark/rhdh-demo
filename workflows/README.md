# Orchestrator workflows

Workflows built and deployed on the cluster (component `orchestrator-workflows`), one GitLab
repo each in the group `workflows`:

```
<workflow>/                     the repo (repo name = workflow id)
├── Chart.yaml, values.yaml,    from _chart/: Argo CD renders the workflow (SonataFlow,
│   templates/, .helmignore     gitops profile, plus its ConfigMaps) from src/
├── Containerfile               from _chart/: the image build (Serverless Logic builder)
├── src/<workflow>.sw.yaml      the workflow definition (Serverless Workflow 0.8)
├── src/application.properties
├── src/schemas/                JSON schemas: the run form in Developer Hub
├── src/specs/                  OpenAPI specs of the REST services it calls
└── catalog-info.yaml           its catalog component (and software template)
```

- A push to `main` runs the Pipeline `workflow-build` in `rhdh-workflows` (EventListener in
  `rhdh-demo-ci`): image `rhdh-workflows/<workflow>:latest`, then a restart of the workflow.
- The ApplicationSet `workflow-apps` makes the Argo CD Application `workflow-<repo>`
  (project `workflows`, namespace `rhdh`) for every repo with a `Chart.yaml`.
- The Orchestrator lists the workflow once its pod registered with the Data Index.
- Calls to Developer Hub (notifications, catalog) use `WORKFLOWS_TOKEN` (Secret
  `rhdh/rhdh-workflow-token`, an `externalAccess` token limited to those plugins).
- Events between workflows go through the Knative Broker `rhdh/default`; `approve-request`
  resumes a workflow waiting in a callback state for `rhdh.approval.decision`.

Platform workflows here (`<name>/` on top of `_chart/`) are seeded into the group by the
gitlab component; demo-specific ones are created there directly.
