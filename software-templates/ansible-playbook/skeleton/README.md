# ${{ values.component_id }}

${{ values.description }}

An Ansible playbook project, owned by **${{ values.owner_name }}**. The layout follows
`ansible-creator`'s playbook project. The sample playbook deploys a small web app to
OpenShift with the `kubernetes.core` collection, using the OpenShift login of whoever
runs it.

| Path | What it is |
|---|---|
| `site.yml` | Deploys the sample app (role `web_app`) and prints its URL |
| `cleanup.yml` | Removes the sample app |
| `roles/web_app/` | The role: `defaults/` (settings), `tasks/`, `templates/` (Kubernetes resources) |
| `inventory/` | Hosts (`hosts.yml`: only localhost, which talks to the OpenShift API) and variables (`group_vars/all.yml`) |
| `collections/requirements.yml` | Collections the project needs (`kubernetes.core`) |
| `ansible.cfg`, `.ansible-lint` | Ansible and ansible-lint settings (lint profile `production`) |
| `.devfile.yaml` | The OpenShift Dev Spaces workspace |
| `ci/`, `environments/ci.yaml` | The CI pipeline, applied by Argo CD to namespace `demo-${{ values.component_id }}` |

## In OpenShift Dev Spaces

Open the workspace from the component's *OpenShift Dev Spaces* link in Developer Hub, or
[here](https://devspaces.__APPS_DOMAIN__/#https://gitlab.__APPS_DOMAIN__/development/${{ values.component_id }}).
The workspace has ansible-core, ansible-lint, ansible-navigator, `oc` and the Ansible VS
Code extension. It installs the collections when it starts.

Run the tasks from *Terminal → Run Task… → devfile*:

1. **Install the collections** (runs at start; again after you change `requirements.yml`)
2. **Deploy the sample app**: runs `site.yml`. The app goes to your workspace's own
   OpenShift project, and the last task prints its URL.
3. **Lint**: `ansible-lint`, the same check the CI runs
4. **Remove the sample app**: runs `cleanup.yml`

Or run the commands in a terminal:

```shell
ansible-playbook site.yml
ansible-playbook site.yml -e "web_app_message='Hello again'"   # change the page
ansible-playbook cleanup.yml
```

The app's resources carry the label `backstage.io/kubernetes-id: ${{ values.component_id }}`,
so the component's *Kubernetes* and *Topology* tabs in Developer Hub show the deployed app.

Outside Dev Spaces, log in with `oc login` and name a project you may write to:
`ansible-playbook site.yml -e web_app_namespace=<project>`.

## CI

Every push to `main` runs the pipeline `${{ values.component_id }}-ci` in namespace
`demo-${{ values.component_id }}`. It installs the collections, runs `ansible-lint`, and
runs `ansible-playbook --syntax-check` on each playbook. Runs show on the component's
*CI* tab. Argo CD keeps the pipeline in sync with `ci/` (application
`${{ values.component_id }}-ci`).
