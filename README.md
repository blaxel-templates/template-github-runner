# Blaxel GitHub Runner

Run GitHub Actions jobs on ephemeral Blaxel micro-VMs. Each workflow job gets a fresh runner that connects to GitHub with a just-in-time configuration and is discarded after the job completes.

## Prerequisites

- A Blaxel workspace
- The Blaxel CLI installed and authenticated
- A GitHub repository where you can install the Blaxel GitHub App

## Configure

Update the allowed repositories in `blaxel.toml`:

```toml
[githubRunner]
repositories = ["your-org/your-repository"]
```

Adjust memory, timeout, or ephemeral volume sizes if your workflows need different resources.

## Deploy

```bash
bl deploy
```

The initial image build can take several minutes.

## Connect GitHub

1. Open the deployed job in the Blaxel console.
2. Open **Settings** and find **GitHub Runner**.
3. Install the Blaxel GitHub App for the repository.
4. Redeploy the job without rebuilding the image:

```bash
bl deploy --skip-build
```

## Add a workflow

Copy `examples/workflow.yml` into your repository as `.github/workflows/blaxel-runner.yml`. Update `YOUR_WORKSPACE/github-runner` to use your Blaxel workspace and deployed job name.

The runner image is language-neutral. Your workflow can install and run any tools supported by the image.
