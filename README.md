# GitHub Runner Action

Run self-hosted GitHub runners inside a GitHub-hosted runner. GitHub counterpart of
[gitlab-runner-action](https://github.com/htilssu/gitlab-runner-action).

Runners are registered, serve jobs until `timeout`, finish the job in progress, then unregister
(also when the workflow is cancelled).

## Inputs

| Name | Description | Required | Default |
|---|---|---|---|
| `token` | PAT that can manage runners of the target | Yes | |
| `url` | `https://github.com/owner/repo` or `https://github.com/org` | No | current repository |
| `name` | Runner name prefix | No | `gha-<run_id>-<job>` |
| `labels` | Comma separated extra labels | No | `github-runner-action` |
| `concurrent` | Number of runners, one job each | No | `1` |
| `timeout` | Seconds before runners stop accepting jobs | No | `21000` |

`GITHUB_TOKEN` cannot register runners. Use a fine-grained PAT:

- Repository: **Administration: Read and write**
- Organization: **Self-hosted runners: Read and write**

Classic PAT: `repo` for a repository, `admin:org` for an organization.

## Usage

```yaml
name: GitHub Runner Service
on: workflow_dispatch
jobs:
  runner:
    runs-on: ubuntu-latest
    steps:
      - uses: htilssu/github-runner-action@main
        with:
          token: ${{ secrets.RUNNER_PAT }}
          url: https://github.com/owner/repo
          labels: my-runner
          concurrent: 4
```

Then in the target repository:

```yaml
jobs:
  build:
    runs-on: my-runner
```

## Limits

- Linux x64/arm64 and github.com only.
- Hosted jobs are killed after 6 hours. With the default timeout, a job started near the end has about 10 minutes left.
- Runners share one VM: CPU, RAM, disk, ports and Docker daemon.

## Security

Jobs run directly on the VM with passwordless sudo and can reach the PAT. Only serve repositories you trust, never
public repositories that run workflows from forks. Scope the PAT to the target only.

## Terms

[GitHub's terms](https://docs.github.com/en/site-policy/github-terms/github-terms-for-additional-products-and-features#actions)
forbid using hosted runners for work unrelated to the repository running the workflow, and restrict excessive use in
public repositories. Run this action from the repository whose jobs it serves.
