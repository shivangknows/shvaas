# DevSecOps runbook: do it in this order

All commands run in WSL from the repo root unless stated. Work on a `devsecops` branch and merge through a pull request, because every push to `main` redeploys Vercel and Render.

## 0. Apply the files (15 min)

```bash
git checkout main && git pull
git checkout -b devsecops
# Unzip the bundle over the repo root, accepting overwrites of
# client/package.json, client/package-lock.json and Server/package-lock.json.
git status          # review every new and changed file
```

Check that nothing unwanted came along:

```bash
git status --short | grep -E "node_modules|shvaas-app|\.env"   # must print nothing
```

Verify the client installs and builds exactly as Docker will:

```bash
cd client && npm ci && npm run build && cd ..
```

The two history checks from the handoff (already run on a clone, repeat to be sure):

```bash
git log --all --oneline -- client/.env Server/.env    # must print nothing
gitleaks detect --source . -v                          # clean (the old Groq key is allowlisted by commit)
```

Commit and push the branch:

```bash
git add -A
git commit -m "Add DevSecOps pipeline"
git push -u origin devsecops
```

## 1. GitHub settings (10 min)

Repo > Settings > Secrets and variables > Actions > **Variables** tab. Add these, using the same values already in Vercel:

`REACT_APP_BACKEND_URL`, `REACT_APP_FIREBASE_API_KEY`, `REACT_APP_FIREBASE_AUTH_DOMAIN`, `REACT_APP_FIREBASE_PROJECT_ID`, `REACT_APP_FIREBASE_STORAGE_BUCKET`, `REACT_APP_FIREBASE_MESSAGING_SENDER_ID`, `REACT_APP_FIREBASE_APP_ID`

`AWS_ROLE_ARN` and `AWS_REGION` come in step 5.

Open the Actions tab. The `devsecops` workflow should already be running on your push. Fix anything red before moving on (see "If a job fails" below).

## 2. Gitleaks: the failing run (15 min)

Install the local hook (PowerShell or WSL):

```bash
pip install pre-commit
pre-commit install
```

Prove it works, on a throwaway branch. The fake value is built from four pieces, so it never appears as one string in this file. If it did, this file would fail the secret scan itself.

```powershell
git checkout -b test-secret
$k = "k8Jd92Lp" + "QzX4vN7m" + "T1bR5wYc" + "3HfG6sAe"
Set-Content client/src/leak.js "const internalApiKey = `"$k`";"
git add client/src/leak.js
git commit -m "test: fake secret"                  # the pre-commit hook blocks this. Screenshot it.
git commit --no-verify -m "test: fake secret"      # bypass the hook on purpose
git push -u origin test-secret                     # CI fails on the gitleaks job. Screenshot it.
```

This is a made-up string, not a real credential. It is a generic-looking key on purpose: GitHub's push protection only blocks recognised providers such as AWS or Stripe keys, so the push goes through and the failure shows up in your own pipeline. Never put provider-shaped fake keys (AWS, GitHub, Slack, Stripe) in a file you commit.

Then clean up:

```powershell
git checkout devsecops
git branch -D test-secret
git push origin --delete test-secret
```

## 3. Semgrep and dependencies (30 min)

Both run in CI. Read the logs on the Actions tab. The numbers in the README "Before and after" table were measured with a local copy of the community rules, so your CI numbers can differ slightly. Record yours.

## 4. Docker, Trivy, before/after (45 min)

Local build and run:

```bash
cd client
docker build -t shvaas-client:local \
  --build-arg REACT_APP_BACKEND_URL=https://shvaas-backend.onrender.com .
docker run --rm -p 8080:8080 shvaas-client:local      # open http://localhost:8080
docker run --rm shvaas-client:local id                 # uid=101(nginx), not root
```

Before/after table: Actions tab > **baseline-insecure-scan** > Run workflow. Copy the table from the run summary into the README.

## 5. AWS release role and ECR (45 min)

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

If apply says the GitHub OIDC provider already exists, run again with `-var create_oidc_provider=false`.

Copy the outputs into GitHub Variables: `github_release_role_arn` becomes `AWS_ROLE_ARN`, `aws_region` becomes `AWS_REGION`. Commit the generated `terraform/.terraform.lock.hcl`.

The release job only runs after merging to `main`. ECR tags are immutable, and the job pushes one tag per commit SHA.

## 6. Kubernetes locally and branch protection (45 min)

```bash
kind create cluster --name shvaas --config k8s/kind-config.yaml
kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.29.1/manifests/calico.yaml
kubectl wait --for=condition=Ready nodes --all --timeout=300s
kind load docker-image shvaas-client:local --name shvaas
kubectl apply -f k8s/namespace.yaml -f k8s/service.yaml -f k8s/networkpolicy.yaml
sed "s|shvaas-client:placeholder|shvaas-client:local|" k8s/deployment.yaml | kubectl apply -f -
kubectl -n shvaas rollout status deployment/shvaas-client
kubectl apply -f k8s/tests/allowed-client.yaml && kubectl apply -f k8s/tests/blocked-client.yaml
kubectl -n shvaas logs job/allowed-client      # PASS: allowed pod reached the app
kubectl -n shvaas logs job/blocked-client      # PASS: unlabeled pod was blocked
```

Branch protection (after the workflow has run once, so the check names exist):

```bash
gh api -X PUT repos/shivangknows/shvaas/branches/main/protection --input - <<'EOF'
{
  "required_status_checks": {
    "strict": true,
    "contexts": ["gitleaks", "semgrep", "npm-audit (client)", "npm-audit (Server)",
                 "trivy-fs", "checkov", "build", "image-scan", "deploy-kind"]
  },
  "enforce_admins": false,
  "required_pull_request_reviews": null,
  "restrictions": null
}
EOF
```

Or do it in Settings > Branches > Add rule for `main` > Require status checks. Without this, "blocking merges" is not actually true.

## 7. Merge and finish (30 min)

Open a pull request from `devsecops` to `main`. When all checks are green, merge. Vercel and Render redeploy from `main` as before. Confirm the chatbot still works on the live site. Then complete the README: screenshots, Trivy numbers, demo video.

## If a job fails

| Job | Likely cause | Fix |
|---|---|---|
| gitleaks | a real secret in the diff | remove it, rotate it, rewrite history if needed |
| semgrep | new WARNING/ERROR finding | fix the code, or add `// nosemgrep: <rule-id>` with a reason |
| npm-audit | new HIGH/CRITICAL in a shipped package | `npm audit fix` in that folder, or an `overrides` entry |
| trivy-fs | same, found by Trivy | same |
| checkov | misconfigured file | fix it, or add a documented skip annotation |
| build | Docker or npm error | reproduce locally with the `docker build` above |
| image-scan | CVE in the base image | bump the pinned `node` / `nginx-unprivileged` tag in `client/Dockerfile` |
| deploy-kind | rollout or NetworkPolicy test failed | read the "Show cluster state on failure" step |
| release | AWS role or variables wrong | check `AWS_ROLE_ARN`, `AWS_REGION`, and that you merged to `main` |

## Notes and limits

- The Docker, kind and AWS steps could not be run in the environment that built these files, so the first CI run is their real test. The scanners (Gitleaks, Semgrep, Checkov) and the npm install and build were run for real.
- Render: the repo has no Dockerfile in `Server/`, so Render cannot be building it with Docker. It is almost certainly on the Node runtime. Confirm in Render > Settings. Nothing here changes how the server deploys.
- The nginx config does not set a Content-Security-Policy, because Firebase and the chat API need a carefully tuned one. Add it later and test the login flow.