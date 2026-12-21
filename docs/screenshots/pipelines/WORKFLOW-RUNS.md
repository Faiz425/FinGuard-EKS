# FinGuard GitHub Actions evidence

> Historical record of the original NGINX-based project. The Envoy Gateway migration is documented in the current project README.

Job and step results were checked through the authenticated GitHub Actions API. Browser captures show historical runs from the private repository. Skipped jobs are omitted from the job records below.

## Browser captures

| Run or job | Browser capture | What it shows |
| --- | --- | --- |
| [Stage 1 AWS](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) | [Run summary](pipeline1-stage1-aws-success.png) · [Webpage crop](pipeline1-stage1-aws-page.png) | Format, validation, Checkov, AWS plan and apply |
| [Stage 2 bootstrap](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759) | [Run summary](pipeline1-stage2-bootstrap-success.png) | Format, validation, Checkov and Helm/CRD bootstrap |
| [Stage 2 Kubernetes](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599) | [Run summary](pipeline1-stage2-kubernetes-success.png) | Format, validation, Checkov and full Stage 2 apply |
| [Application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) | [Run summary](pipeline2-deployment-success.png) · [Webpage crop](pipeline2-deployment-page.png) | All four jobs succeeded |
| [Security scans](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689/job/144432914726) | [Job steps](pipeline2-security-scans.png) | Unit tests, Checkov and Trivy filesystem scan |
| [Image build and signing](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689/job/144433007072) | [Job steps](pipeline2-image-signing.png) | ECR login, Docker push, Trivy digest scan and keyless Cosign signing |
| [Post-deployment verification](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689/job/144432914058) | [Job steps](pipeline2-post-deployment-verification.png) | Cluster connectivity and Argo CD revision, image, rollout and probe verification |

The job captures show step names and conclusions with individual logs collapsed. The independent [CA-verified probe responses](../infrastructure/live-application-and-monitoring.txt) record the health and readiness results directly.

## Job records

| Run | Job | Conclusion |
| --- | --- | --- |
| [46989418358 Earlier Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358) | [Terraform Apply (Stage 1 - AWS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358/job/143862102237) | success |
| [46989418358 Earlier Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358) | [Format & Validate](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358/job/143862102467) | success |
| [46989418358 Earlier Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358) | [Terraform Plan (Stage 1 - AWS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358/job/143862193975) | success |
| [46989418358 Earlier Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358) | [Checkov Security Scan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358/job/143862196388) | success |
| [46992253971 Earlier Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46992253971) | [Checkov Security Scan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46992253971/job/143862641297) | success |
| [46992253971 Earlier Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46992253971) | [Format & Validate](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46992253971/job/143862641690) | success |
| [46992253971 Earlier Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46992253971) | [Terraform Apply (Stage 2 - K8s)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46992253971/job/143863432702) | success |
| [47001959798 Earlier successful application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798) | [Security Scans (Checkov + Trivy FS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798/job/143896725693) | success |
| [47001959798 Earlier successful application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798) | [Docker Build, Scan & Push](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798/job/143898063218) | success |
| [47001959798 Earlier successful application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798) | [Update GitOps Manifest](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798/job/143898586125) | success |
| [47001959798 Earlier successful application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798) | [Post-Deploy Verification](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798/job/143898680584) | success |
| [47121968934 Earlier Stage 1 CI attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934) | [Format & Validate](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934/job/144308085865) | success |
| [47121968934 Earlier Stage 1 CI attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934) | [Checkov Security Scan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934/job/144308086335) | success |
| [47121968934 Earlier Stage 1 CI attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934) | [Terraform Plan (Stage 1 - AWS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934/job/144308953512) | success |
| [47121968934 Earlier Stage 1 CI attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934) | [Terraform Apply (Stage 1 - AWS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47121968934/job/144309296293) | failure |
| [47141121429 Final Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) | [Format & Validate](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429/job/144376614963) | success |
| [47141121429 Final Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) | [Checkov Security Scan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429/job/144376614252) | success |
| [47141121429 Final Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) | [Terraform Plan (Stage 1 - AWS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429/job/144377450222) | success |
| [47141121429 Final Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) | [Terraform Apply (Stage 1 - AWS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429/job/144377920338) | success |
| [47143746759 Final Stage 2 bootstrap](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759) | [Terraform Bootstrap (Stage 2 - K8s Helm Releases)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759/job/144389092983) | success |
| [47143746759 Final Stage 2 bootstrap](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759) | [Checkov Security Scan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759/job/144389095378) | success |
| [47143746759 Final Stage 2 bootstrap](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759) | [Format & Validate](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759/job/144389191931) | success |
| [47147805599 Final Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599) | [Checkov Security Scan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599/job/144400591707) | success |
| [47147805599 Final Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599) | [Format & Validate](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599/job/144400592147) | success |
| [47147805599 Final Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599) | [Terraform Apply (Stage 2 - K8s)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599/job/144401479565) | success |
| [47150003978 Earlier application release attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978) | [Security Scans (Checkov + Trivy FS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978/job/144408516424) | success |
| [47150003978 Earlier application release attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978) | [Docker Build, Scan & Push](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978/job/144410474063) | success |
| [47150003978 Earlier application release attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978) | [Update GitOps Manifest](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978/job/144411215746) | success |
| [47150003978 Earlier application release attempt](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978) | [Post-Deploy Verification](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47150003978/job/144411322845) | failure |
| [47151090689 Final application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) | [Post-Deploy Verification](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689/job/144432914058) | success |
| [47151090689 Final application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) | [Security Scans (Checkov + Trivy FS)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689/job/144432914726) | success |
| [47151090689 Final application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) | [Update GitOps Manifest](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689/job/144432915306) | success |
| [47151090689 Final application release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) | [Docker Build, Scan & Push](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689/job/144433007072) | success |

## Pipeline 2 step verification

| Job | Verified steps |
| --- | --- |
| Security and tests | Test FinGuard application (success), Run Checkov (Terraform) (success), Run Checkov (Helm-rendered K8s manifests) (success), Run Trivy Filesystem Scan (success) |
| Image build and promotion | Build and push Docker image (success), Scan the candidate image by digest (success), Sign with cosign (success), Post Build and push Docker image (success) |
| Post-deployment | Verify cluster connectivity (success), Verify Argo CD revision and deployment image (success) |

The Stage 1 failure in run 47121968934 was superseded by the [successful Stage 1 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429). The failed post-deployment job in run 47150003978 was superseded by the [successful release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689). Both earlier attempts remain in the job records above.
