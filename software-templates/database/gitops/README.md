{%- set names = {'postgresql': 'PostgreSQL 18', 'mysql': 'MySQL 8.4', 'mariadb': 'MariaDB 11.8'} %}
{%- set images = {'postgresql': 'registry.redhat.io/rhel10/postgresql-18', 'mysql': 'registry.redhat.io/rhel10/mysql-84', 'mariadb': 'registry.redhat.io/rhel10/mariadb-118'} %}
# ${{ values.component_id }}

${{ values.description }}

A persistent **${{ names[values.db_type] }}** database (Red Hat image `${{ images[values.db_type] }}`)
in the OpenShift project **${{ values.namespace }}**, deployed by Argo CD from this repository
(application **${{ values.component_id }}-database**, synced automatically on every push to
`main`).

| | |
|---|---|
| Service | `${{ values.component_id }}.${{ values.namespace }}.svc:${{ '5432' if values.db_type == 'postgresql' else '3306' }}` |
| Database | `${{ values.database_name }}` |
| User | `${{ values.database_user }}` |
| Password | Secret `${{ values.component_id }}-credentials`, key `database-password` |
| Data | PersistentVolumeClaim `${{ values.component_id }}-data` (${{ values.storage }}) |

## Credentials

The password isn't in Git: on the first sync the job in `manifests/credentials.yaml` creates
the Secret `${{ values.component_id }}-credentials` with a random password and never changes
it. Keys: `database-name`, `database-user`, `database-password`, `database-root-password`,
`host`, `port` and `uri`.

The team **${{ values.owner_name }}** is admin of the project, so its members can read the
Secret:

- **OpenShift console:** [Secret ${{ values.component_id }}-credentials](https://console-openshift-console.__APPS_DOMAIN__/k8s/ns/${{ values.namespace }}/secrets/${{ values.component_id }}-credentials)
  → *Reveal values* (or: project **${{ values.namespace }}** → *Workloads* → *Secrets*).
- **Command line:**

```shell
oc get secret ${{ values.component_id }}-credentials -n ${{ values.namespace }} -o jsonpath='{.data.database-password}' | base64 -d
```

Applications in the cluster read the values from that Secret, e.g.:

```yaml
env:
  - name: DB_PASSWORD
    valueFrom:
      secretKeyRef: {name: ${{ values.component_id }}-credentials, key: database-password}
```

## Connect

A SQL shell in the database pod (as **${{ values.owner_name }}**; the pod has the credentials in
its environment):

```shell
{%- if values.db_type == 'postgresql' %}
oc rsh -n ${{ values.namespace }} deploy/${{ values.component_id }} psql -d ${{ values.database_name }}
{%- else %}
oc rsh -n ${{ values.namespace }} deploy/${{ values.component_id }} sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mysql -u "$MYSQL_USER" "$MYSQL_DATABASE"'
{%- endif %}
```

## Layout

| Path | What |
|---|---|
| `environments/database.yaml` | Tells the platform's Argo CD which application to create and where |
| `manifests/` | Namespace, the team's admin role, credentials job, PersistentVolumeClaim, Deployment, Service |
| `docs/`, `mkdocs.yaml` | This page as TechDocs in Developer Hub (`docs/index.md` is generated from this README) |
| `catalog-info.yaml` | The database as a `Resource` in Developer Hub |

Deleting the Argo CD application deletes the project, including the data.
