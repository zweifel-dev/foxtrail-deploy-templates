# Getting a license key

Every self-hosted Foxtrail needs a license key from [licensing.foxtrail.tech](https://licensing.foxtrail.tech).

- **Trial:** start a 30-day trial at [licensing.foxtrail.tech/core](https://licensing.foxtrail.tech/core) with your work email. No card is needed. The key is on the page the emailed link opens, and in the email.
- **Plans:** Core and Enterprise, per seat with a 5-seat minimum. A seat is anyone who signs in. Enterprise adds single sign-on pinned to your Microsoft tenant, custom roles, the MCP usage audit, audience views and the reviewed knowledge layer. See [Pricing](https://foxtrail.tech/pricing); Enterprise is bought at [licensing.foxtrail.tech/buy](https://licensing.foxtrail.tech/buy).
- **Your keys:** [licensing.foxtrail.tech/licenses](https://licensing.foxtrail.tech/licenses) shows them, upgrades Core to Enterprise and opens billing.

Questions, or hosting by us: support@foxtrail.tech.

## Put the key in place

Store the key, one line of text, as `FOXTRAIL_LICENSE_KEY`:

- Helm chart: in the Secret `foxtrail` ([Create the Secrets](kubernetes.md#2-create-the-secrets)).
- Containers: as a secret environment variable, or a mounted file named by `FOXTRAIL_LICENSE_KEY_FILE`.
- Compose: in `secrets/license.key`.

To change plans, replace the key and restart Foxtrail. The image stays the same.

## The daily check-in

Foxtrail checks in once a day with the address inside the key, over outbound HTTPS ([Outbound access](prerequisites.md#outbound-access)). It sends counts only, never names or code; **Settings > License** shows the last report as sent. If check-ins fail, Foxtrail shows a notice after 3 days and becomes read-only after 30 days until one succeeds. Nothing is deleted. See [License](https://docs.foxtrail.tech/administration/license).

Agent telemetry and the SDK use an ingestion token, not the license key.
