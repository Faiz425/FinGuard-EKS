# Repository hygiene review

Reviewed 3 December 2026 on the local `main` checkout. The starting worktree contained existing edits to the application, its tests, the release workflow, the Helm chart, the project board and documentation. The review checked tracked paths, ignored files, naming patterns in Git history and references from workflows, scripts, Terraform and documentation. The commands returned filenames and metadata only for suspected sensitive material.

## Removed files

| Paths | Reason | Size before cleanup |
| --- | --- | ---: |
| `index.yaml`, `prom-index.yaml`, `argocd-index.yaml` | Downloaded Helm repository indexes. The Helm and Terraform definitions refer to their upstream repositories directly. A checkout can recover the old copies from Git. | 36,296,042 bytes |
| `run_plan.ps1`, `run_plan2.ps1` | Two identical local wrappers that change to the Stage 2 directory and run Terraform plan. The staged deployment script and the Terraform workflow already cover this operation. No callers were found. | 174 bytes |
| `app/__pycache__/app.cpython-314.pyc`, `app/__pycache__/test_app.cpython-314.pyc` | Python bytecode for the current sources. Their parent directory can be removed once empty. | 170,792 bytes |

Removed seven files and the resulting empty `app/__pycache__/` directory. Files totalled 36,467,008 bytes, about 34.8 MiB of workspace files. Git history still contains the tracked files.

## Sensitive and generated files

| Finding | Disposition |
| --- | --- |
| `infra/envs/dev/tfplan` | The saved plan contained embedded Terraform state. Removed from the published tree and retained locally. |
| `infra/envs/dev/stage2-k8s/terraform.tfvars.backup-20261202-192645` and `terraform.tfvars.backup-20261202-192714` beside it | Both contained literal Grafana password values. Removed from the published tree and retained locally. |
| `infra/bootstrap/$plan` | The local bootstrap plan was excluded and is covered by a path-specific ignore rule. |
| Local-only state, state backups, plan files, tfvars, generated Helm values, a private key file and the FinGuard database | Retained in the workspace. State and backups are recovery material. Local databases contain workspace and session records. The existing ignored `actions-runner/` installation and provider caches were retained for reproducibility and local validation. |
| Nested Stage 2 paths, `ca.b64`, and `lock.json` | Retained. The nested monitoring template differs from the active template, and the nested paths also include local Terraform inputs. The earlier diagnostic reports remain part of the assessment record. |

The portfolio review checked for credential values, private keys and sensitive generated artefacts in the changes being published. The removed plan and input backups still exist in earlier Git history. Credential rotation and history remediation require a separate change before any public release.

## Current organisation

The application and tests live in `app/`, Terraform in `infra/`, the deployed chart and Argo CD configuration in `deploy/`, delivery automation in `.github/`, local operations scripts in `scripts/`, and evidence and diagrams in `docs/`. The earlier `k8s/base/` manifests, Terraform state and lock files, assessment reports, virtual environment and application data are retained. The ignore rules cover local environments, Python bytecode, databases and journals, Terraform caches and variable files, and local logs and build output.

## Git and verification summary

This portfolio update covers the README, architecture guide, assessment mapping, project board, editable diagrams, genuine deployment captures and local access scripts. It removes redundant downloads, duplicate wrappers and sensitive generated Terraform artefacts. The application, deployment configuration and CI workflows come from the synchronized branch. [Deployment evidence](screenshots/INDEX.md)

The final verification covered 12 application tests, a local launch at [localhost:8080](http://localhost:8080), browser navigation and authentication, SQLite restart persistence, diagram rendering, relative Markdown links, Helm lint and rendering, and both staged Terraform roots. [Detailed verification](ASSESSMENT.md#portfolio-verification)

## Portfolio release review

The tracked tree was checked for Terraform state and binary plans, private keys and workspace databases. The worktree scan found one ignored local PEM key. Its path has no tracked file or Git history. The tracked text plan reviews, CA input and lock diagnostic are historical troubleshooting artefacts.

A targeted history check confirmed that the removed Terraform plan contains embedded state and that both removed variable backups contain literal Grafana passwords. The repository remains private. Rotate any exposed credentials and remediate the relevant history before changing its visibility.
