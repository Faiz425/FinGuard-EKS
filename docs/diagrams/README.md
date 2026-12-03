# FinGuard diagram sources

| Diagram | Editable source | Vector | PNG |
| --- | --- | --- | --- |
| AWS infrastructure | [Draw.io](aws-infrastructure.drawio) | [SVG](aws-infrastructure.svg) | [3200 × 2300 PNG](aws-infrastructure.png) |
| DevSecOps delivery | [Draw.io](devsecops-delivery.drawio) | [SVG](devsecops-delivery.svg) | [3200 × 1880 PNG](devsecops-delivery.png) |
| Application architecture | [Draw.io](application-architecture.drawio) | [SVG](application-architecture.svg) | [2980 × 1798 PNG](application-architecture.png) |

The editable files are uncompressed Draw.io XML. The backgrounds, boxes, labels, logos and connector waypoints are individual diagram objects. The SVGs use the same layout and embed their icon data. The PNGs were rasterised from the SVGs in Chromium at a 2× device scale. To edit, open the matching `.drawio` file in diagrams.net, adjust the corresponding labels and edges, then export the full page to SVG and PNG at 200% scale. Keep images embedded and verify the export before replacing either version.

## Asset provenance

| Artwork | Source |
| --- | --- |
| Amazon EKS, ECR, VPC, EC2, Route 53, S3 and EBS, AWS IAM and the Elastic Load Balancing Network Load Balancer resource icon | [AWS Architecture Icons](https://aws.amazon.com/architecture/icons/), July 2026 public icon package. Service tiles and the NLB resource icon use the supplied AWS SVGs. |
| GitHub, GitHub Actions, Terraform, Docker, Kubernetes, Argo, Helm, NGINX, Prometheus, Grafana, Trivy, Python, Flask and SQLite | [Simple Icons project icons](https://github.com/simple-icons/simple-icons/tree/develop/icons). The diagrams apply a solid colour where appropriate. |
| cert-manager | [CNCF artwork](https://github.com/cncf/artwork/tree/main/projects/cert-manager). |
| Checkov | [Checkov project artwork](https://github.com/bridgecrewio/checkov/blob/main/docs/web/images/checkov_blue_logo.png). |
| Cosign | [Sigstore community artwork](https://github.com/sigstore/community/tree/main/artwork/cosign). |
| ExternalDNS | The original circular project mark was extracted as a raster asset from slide 13 of the published [AWS Summit Amazon EKS presentation](https://d1.awsstatic.com/events/Summits/awscdmx2023/STP302_AumentarProductividad_E4_20230816_CCEdited.pdf#page=13). [ExternalDNS project](https://github.com/kubernetes-sigs/external-dns). |

Third-party marks identify the technologies in use and remain subject to their respective owners' licence and trademark terms. The topology comes from the [architecture guide](../ARCHITECTURE.md) and the repository configuration. The dashed workspace volume depicts the encrypted gp3 disk provisioned by EBS CSI and verified against the bound application claim.
