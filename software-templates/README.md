# Platform software templates

Software templates every demo gets. The `gitlab` component copies this folder, at the
commit Argo CD synced, into the GitLab repo `platform/software-templates` (replacing
`__APPS_DOMAIN__` with the cluster's apps domain) and keeps it current while that repo has
only seed commits. Developer Hub discovers `catalog-info.yaml` there.

| Template | Creates |
|---|---|
| `quarkus-service`: *Quarkus Service with ArgoCD and a Tekton Pipeline* | `development/<name>` (Quarkus app) and `development/<name>-gitops`; Argo CD apps `<name>-build`, `-dev`, `-preprod`, `-prod`. Push to `main` → build + dev; tag `v1.0` → preprod; release of that tag → prod (preprod and prod empty until promoted) |
| `poi-backend`, `poi-gateway`, `poi-map`: the points-of-interest workshop | A Quarkus backend (national parks), a Quarkus gateway (REST + WebSocket) and an Angular map, all three in one workshop space `demo-<space>`; each push to `main` builds and deploys |
| `orchestrator-greeting`: *Run the Greeting workflow* | Nothing in Git: runs the Orchestrator's sample workflow `greeting` (action `orchestrator:workflow:run`) for a component picked in the form; the run shows on that component's *Workflows* tab. Needs the `orchestrator` component (on by default) |
| `rest-api`: *REST API* | `development/<name>`: a small CRUD API (items) in Java (Quarkus 4 or Spring Boot 4, Java 21), .NET 10 (ASP.NET Core minimal API) or Node.js 22 (Express 5), with tests where the stack has them, an OpenAPI definition (registered as an `API` entity) and a devfile for Dev Spaces. Nothing is built or deployed |
| `database`: *Database* | `development/<name>-gitops` with YAML manifests: a persistent PostgreSQL 18, MySQL 8.4 or MariaDB 11.8 (Red Hat's RHEL 10 images) in project `demo-<name>`; Argo CD app `<name>-database` (auto-sync). A sync-hook Job generates the password into Secret `<name>-credentials` on the first sync (never in Git); the owner team is the project's admin, so it can read the Secret |
| `openshift-project`: *OpenShift Project* | `development/<name>-gitops` with YAML manifests: project `demo-<name>` with a small / medium / large ResourceQuota, a LimitRange and the owner team as admin; Argo CD app `<name>-project` (auto-sync) |
| `ansible-playbook`: *Ansible Playbook Project* | `development/<name>`: an Ansible playbook project (ansible-creator's layout: `site.yml`, role `web_app`, inventory, `collections/requirements.yml`, ansible-lint profile `production`) whose sample playbook deploys a small httpd page to the workspace's own OpenShift project with `kubernetes.core`; devfile with Ansible's Dev Spaces image `ansible-devspaces`. Its `environments/ci.yaml` makes Argo CD app `<name>-ci`: Tekton pipeline `<name>-ci` in `demo-<name>` (ansible-lint + syntax check on every push to `main`, one first run) |

How they run on this platform:
- Every `-gitops` repo has `environments/*.yaml`; the Argo CD ApplicationSet `gitops-envs`
  makes one Application per file, in the owner team's project `team-<team>` (GitLab topic).
  A file names either a Helm chart (`chart:`, the file is its values file) or a folder of
  plain manifests (`manifests:`, used by *Database* and *OpenShift Project*).
- The Helm charts come from `_shared/charts` (`app`: Deployment, Service, Route; `build`:
  Tekton pipelines `<repo>-ci` and `<repo>-promote`, first build).
- GitLab's system hook sends pushes and tags to the EventListener in `rhdh-demo-ci`;
  releases come through a project webhook that every repo in `development` gets.
- Images go to the cluster registry (ImageStream in `demo-<repo>`) or to Quay, organization
  `development`, with the robot credentials in Secret `quay/quay-ci-push`.

## Origin and license

Ported from Red Hat's demo content, licensed under the Apache License 2.0 (see `LICENSE`):

- `quarkus-service/skeleton`: `scaffolder-templates/quarkus-web-template/skeleton` of
  [rhpds/developer-hub-software-templates](https://github.com/rhpds/developer-hub-software-templates)
  (commit 3f5b296), the templates of the RHDP Developer Hub catalog item.
- `poi-*/skeleton`: `scaffolder-templates/poi-*/skeleton` of
  [redhat-scholars/backstage-workshop](https://github.com/redhat-scholars/backstage-workshop)
  (commit ad13e42), the Red Hat Summit 2023 Backstage workshop.

Changes: new `template.yaml` files (GitLab instead of GitHub, the platform's GitOps and CI
instead of Vault, External Secrets, a separate Argo CD and webhook Jobs), new catalog files,
multi-stage `Dockerfile`s (the Maven build runs in the image build) and `.dockerignore`s,
Dev Spaces image `udi-rhel9`, the gateway's backend address, the map's OpenStreetMap tiles
(Mapbox token removed), and the shared Helm charts in `_shared/charts`.
`quarkus-service` is upgraded from Quarkus 2.11.3.Final to 4.0.1 on Java 21 (UBI 10 images),
following the generator's `maven-4.0.1` project: Quarkus REST instead of RESTEasy Classic,
`jakarta.*` imports, the script-only Maven wrapper (Maven 3.9.16); the Dev Spaces workspace
uses the image's JDK 21 (its default is 17, and it has no JDK 25).
The workshop's `poi-backend` and `poi-gateway` are upgraded the same way from Quarkus
2.16.6.Final (`quarkus update`, plus Jackson 3), and `poi-map` from Angular 15 to 22
(`ng update` one major at a time, the application builder, `@bluehalo/ngx-leaflet` instead
of the discontinued `@asymmetrik` packages) on UBI 10 Node.js 24 and nginx 1.26 images.

*REST API*, *Database*, *OpenShift Project* and *Ansible Playbook Project* also publish their README as TechDocs: the
template renders the README a second time into `docs/index.md`, next to an `mkdocs.yaml`, and
the catalog entity has `backstage.io/techdocs-ref: dir:.`.
