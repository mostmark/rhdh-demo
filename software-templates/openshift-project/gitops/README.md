# ${{ values.display_name }}

${{ values.description }}

The OpenShift project **${{ values.namespace }}**, size **${{ values.size }}**, owned by the
team **${{ values.owner_name }}** (admin role). Argo CD (application
**${{ values.project_name }}-project**) applies this repository automatically on every push to
`main`.

| Path | What |
|---|---|
| `environments/project.yaml` | Tells the platform's Argo CD which application to create and where |
| `manifests/namespace.yaml` | The project, with display name and description |
| `manifests/resourcequota.yaml` | The quota: edit the numbers here to resize the project |
| `manifests/limitrange.yaml` | Default requests and limits for containers that set none |
| `manifests/rolebinding.yaml` | The owning team's admin role |
| `catalog-info.yaml` | The project as a `Resource` in Developer Hub |

| Size | CPU requests / limits | Memory requests / limits | PVCs | Storage | Pods |
|---|---|---|---|---|---|
| small | 2 / 4 | 4 / 8 GiB | 5 | 20 GiB | 20 |
| medium | 4 / 8 | 8 / 16 GiB | 10 | 50 GiB | 50 |
| large | 8 / 16 | 16 / 32 GiB | 20 | 100 GiB | 100 |

Deleting the Argo CD application deletes the project and everything in it.
