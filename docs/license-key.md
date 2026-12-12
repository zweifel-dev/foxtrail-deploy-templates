# Getting a license key

Every self-hosted Foxtrail needs a license key. The templates don't include one: you get it from Zweifel Tech, the publisher of Foxtrail, at [licensing.foxtrail.tech](https://licensing.foxtrail.tech).

- **Try it.** Start a 30-day trial at [licensing.foxtrail.tech/core](https://licensing.foxtrail.tech/core) with your work email and open the link it sends. No card is needed. The key is on that page and in your inbox.
- **Buy a plan.** Foxtrail has two plans, Core and Enterprise, priced per seat with a minimum of 5 seats. A seat is anyone who signs in to Foxtrail. Enterprise adds single sign-on pinned to your Microsoft tenant, custom roles, the MCP usage audit, audience views and the reviewed knowledge layer. [Pricing](https://foxtrail.tech/pricing) lists the prices and how to buy each plan. Enterprise is bought at [licensing.foxtrail.tech/buy](https://licensing.foxtrail.tech/buy), and the key is on the page as soon as the payment goes through.
- **Your licenses.** [licensing.foxtrail.tech/licenses](https://licensing.foxtrail.tech/licenses) shows your keys again, upgrades Core to Enterprise and opens the billing portal.

Questions about plans or keys: support@foxtrail.tech. If you'd rather not run Foxtrail yourself, email the same address to ask about hosting.

## Put the key in place

A key is one line of text. Store it as `FOXTRAIL_LICENSE_KEY` in Foxtrail's secret: the Kubernetes Secret `foxtrail` on EKS ([examples/eks/secrets.md](../examples/eks/secrets.md)), the Secrets Manager secret on ECS ([Install on Amazon ECS](ecs.md)), or `secrets/license.key` in the Compose trial.

Moving from the trial to a plan, or from Core to Enterprise, uses the same image: replace the key and restart Foxtrail, and the plan's features follow the key. When a renewed key arrives, Settings > License shows it with the sentence to put it in the secret.

## The daily check-in

Foxtrail checks in with the address inside the key once a day, over outbound HTTPS. It sends counts only, never names, code or repository names; Settings > License shows the last report exactly as sent. If a check-in can't get through, Foxtrail shows a notice after 3 days and becomes read-only after 30 days, until a check-in succeeds. Nothing is deleted. See [Outbound access](prerequisites.md#outbound-access) for the network rule, and Foxtrail's [License](https://foxtrail.tech/docs/administration/license) page for the details.

The SDK and agent telemetry need no license key: agents send to your Foxtrail with an ingestion token.
