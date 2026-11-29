# Shvaas

A wellness app: React client (Vercel), Express server (Render), Firebase for auth and data, and a Groq-powered chat guide.

This repo also contains a **DevSecOps pipeline** that scans every change for secrets, insecure code, vulnerable dependencies and misconfigured infrastructure, then builds, scans, deploys and releases a hardened container image. Nothing ships unless every scan passes.

## Pipeline

```mermaid
flowchart LR
    A[git commit] -->|pre-commit + Gitleaks| B[push / PR]
    B --> C1[Gitleaks<br/>secrets]
    B --> C2[Semgrep<br/>code]
    B --> C3[npm audit + Trivy fs<br/>dependencies]
    B --> C4[Checkov<br/>Docker / K8s / Terraform]
    C1 & C2 & C3 & C4 --> D[Docker build<br/>non-root nginx]
    D --> E[Trivy image scan<br/>fail on CRITICAL/HIGH]
    E --> F[kind deploy<br/>+ NetworkPolicy test]
    F -->|main only| G[Push to AWS ECR<br/>via GitHub OIDC]
```

| # | Stage | Tool | Blocks on | Runs |
|---|---|---|---|---|
| 1 | Developer machine | pre-commit + Gitleaks | a secret in the commit | every `git commit` |
| 2 | Secrets | Gitleaks Action | a secret anywhere in full history | every push and PR |
| 3 | Code (SAST) | Semgrep | WARNING/ERROR findings in JS, Node, React, Dockerfiles | every push and PR |
| 4 | Dependencies | npm audit + Trivy fs | known HIGH/CRITICAL CVEs in shipped packages | every push and PR |
| 5 | Infrastructure files | Checkov | misconfigured Dockerfile, Kubernetes YAML, Terraform, workflows | every push and PR |
| 6 | Build | Docker multi-stage | needs stages 2 to 5 | after scans |
| 7 | Image scan | Trivy image | CRITICAL/HIGH CVEs in the final image | after build |
| 8 | Deploy and verify | kind + kubectl + Calico | app not healthy, or NetworkPolicy not enforced | after image scan |
| 9 | Release | GitHub OIDC + IAM role + ECR | only runs on `main`, no stored AWS keys | after deploy |
| 10 | Runtime | Kubernetes hardening | non-root, read-only filesystem, dropped capabilities, limits, NetworkPolicy | at deploy |

Workflow: [`.github/workflows/devsecops.yml`](.github/workflows/devsecops.yml).
Release role: [`terraform/`](terraform/) (trusts only this repo's `main` branch).
Run it yourself: [`docs/RUNBOOK.md`](docs/RUNBOOK.md).

## Before and after

Numbers marked "measured" were taken on the repo while building the pipeline. Fill the rest from your first CI runs.

| Check | Before | After | Source |
|---|---|---|---|
| Secrets in git history (Gitleaks) | 1 (hardcoded Groq key, since revoked) | 0 (key allowlisted by commit with a written reason) | measured |
| Server dependencies (npm audit) | 6 (1 critical, 3 high, 2 moderate) | 1 moderate | measured |
| Client dependencies, shipped runtime only | 9 (2 critical, 5 high, 2 moderate) | 0 | measured |
| Client dependencies, everything incl. build tools | 60 (4 critical, 35 high) | 34 (0 critical, 20 high), all build-time only | measured |
| Semgrep findings (community rules, local run) | 4 (2 warning, 2 info) | 0 blocking (2 false positives suppressed with a reason, 2 info below the gate) | measured |
| Checkov on `Dockerfile.insecure` vs `Dockerfile` | 2 failed checks | 0 failed checks | measured |
| Checkov on Kubernetes, Terraform, workflows | 5 failed on first run | 0 failed (exceptions documented in the files) | measured |
| Trivy image CVEs, `Dockerfile.insecure` vs `Dockerfile` | _fill in_ | _fill in_ | run the `baseline-insecure-scan` workflow |

## Screenshots

_Add after your first runs:_ failing Gitleaks run on the fake-secret test branch, passing full pipeline, Trivy before/after table, `kubectl get pods` in the `shvaas` namespace, NetworkPolicy test jobs, ECR image list.

## Problems faced and how they were solved

- **Hardcoded API key in a public repo.** A Groq key was committed in `Server/server.js`. It was revoked, the code now reads `GROQ_API_KEY` from the environment, and Gitleaks now guards against a repeat. The old commits stay in history, so they are allowlisted by commit SHA with a written reason, not hidden.
- **`node_modules` and a broken nested git folder were committed.** Removed and ignored. The root `.gitignore` had been saved as UTF-16 by PowerShell, so Git silently ignored it. Re-saved as UTF-8.
- **`npm ci` failed in `client/`.** The lockfile was out of sync with `package.json`, which would have broken the Docker build. Regenerated.
- **A retired AI model broke the chatbot.** Groq retired `llama-3.3-70b-versatile`. Switched to `openai/gpt-oss-120b`.
- **Create React App puts build tools in `dependencies`.** That made `npm audit` report dozens of build-only issues as if they shipped. Build tools moved to `devDependencies`, the audit gates on shipped packages only (`--omit=dev`), and one Firebase-related finding was fixed with a targeted `overrides` entry instead of a breaking downgrade.
- **Semgrep flagged public Firebase settings as secrets.** They are public identifiers that ship to every browser, so the two build-arg lines carry an inline exception with the reason.
- **Default kind networking ignores NetworkPolicy.** Calico is installed in the test cluster, and a pair of test jobs proves an unlabeled pod is actually blocked.
- **The Trivy GitHub Action was compromised in March 2026.** Every third-party action in the workflows is pinned to a full commit SHA, and the Trivy action is on a release published after the incident.

## Configuration

Never commit `.env` files. Public build-time values (`REACT_APP_*`) live in GitHub **Variables**; real secrets live only in Render's environment (`GROQ_API_KEY`).
