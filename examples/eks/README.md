# Example: Amazon EKS

Values for installing the Helm chart on Amazon EKS behind an AWS Application Load Balancer. The steps are those of [Install on Kubernetes](../../docs/kubernetes.md); this page lists only what differs on EKS.

| File | Use |
| --- | --- |
| `values.yaml` | Password sign-in, internal load balancer. |
| `values-microsoft-sign-in.yaml` | Microsoft sign-in. |
| `values-collector.yaml` | With the OpenTelemetry Collector. |
| `storageclass-gp3.yaml` | A gp3 StorageClass, for clusters that have none. |
| [secrets.md](secrets.md) | The Secrets, including how to keep them in AWS Secrets Manager. |

## What the cluster needs

- EKS 1.34 or later with amd64 nodes.
- The [AWS Load Balancer Controller](https://docs.aws.amazon.com/eks/latest/userguide/aws-load-balancer-controller.html), for the Ingress.
- The [Amazon EBS CSI driver](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) and a gp3 StorageClass. New clusters have none: `kubectl apply -f examples/eks/storageclass-gp3.yaml`.
- A certificate in AWS Certificate Manager for Foxtrail's host name.
- Private subnets with outbound HTTPS (a NAT gateway).

## Install

Run from the root of this repository.

1. Create the database and roles: [Database setup](../../docs/database.md). RDS for PostgreSQL 16 works; keep automated backups on.
2. Create the namespace and the Secrets, as [secrets.md](secrets.md) shows.
3. Copy `examples/eks/values.yaml` to `my-values.yaml` and set `publicUrl`, `github.appId`, `initialAdmin.email` and `ingress.certificateArn`.
4. Install:

   ```sh
   helm install foxtrail ./charts/foxtrail -n foxtrail -f my-values.yaml
   ```

5. When the load balancer exists (`kubectl get ingress -n foxtrail foxtrail`), point a DNS record for your host name at its address.
6. Open your address and sign in as the initial administrator.

## Load balancer settings

The example values set `ingress.className: alb`. With that class the chart adds the AWS Load Balancer Controller's annotations (IP targets, HTTP 80 and HTTPS 443, health check `GET /healthz`) and reads two more values:

| Value | Notes |
| --- | --- |
| `ingress.scheme` | `internal` (default) or `internet-facing`. With `internal`, GitHub cannot deliver webhooks and repositories refresh on the schedule. |
| `ingress.certificateArn` | The ACM certificate for `publicUrl`'s host. Required with `className: alb`. |

`ingress.annotations` is merged over the chart's ALB annotations.

## EKS notes

- **NetworkPolicy.** EKS enforces NetworkPolicies only when the VPC CNI's network policy agent is on. Turn it on before you set `networkPolicy.enabled: true`.
- **Service account.** Foxtrail needs no AWS permissions. `serviceAccount.annotations` is there if your cluster requires an IAM role annotation anyway.
- **Database access.** If `/healthz` answers 503 with `"check": "database"`, check that the RDS security group admits the nodes or pods.
