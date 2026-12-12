# Try Foxtrail on one machine

A Docker Compose trial from the `compose` folder. Not for production: one machine, its own database, no backups. You need Docker, a [GitHub App](prerequisites.md#github-app) and a [license key](license-key.md).

1. Copy the settings and replace every value:

   ```sh
   cd compose
   cp .env.example .env
   ```

2. Put `github-app.pem` and `license.key` in `compose/secrets/`.
3. Run `docker compose up -d --wait`.
4. Open http://localhost:8000 and sign in as the initial administrator. Only this machine can reach it.

To serve other machines over HTTPS, set `FOXTRAIL_HOST` and `FOXTRAIL_PUBLIC_URL=https://<FOXTRAIL_HOST>` in `.env`, then run `docker compose --profile https up -d`. Caddy gets a Let's Encrypt certificate if the name resolves to this machine and ports 80 and 443 are open to the internet. For a private name, set `FOXTRAIL_TLS=internal`.

`docker compose stop` and `start` stop and start it. `docker compose down -v` deletes everything, the database included.

Next, in Foxtrail: [connect GitHub, Jira and your other tools](https://docs.foxtrail.tech/administration/integrations), [give people access](https://docs.foxtrail.tech/administration/users-and-roles), and have each engineer [set up their AI tool](https://docs.foxtrail.tech/get-started/connect-claude-code).

When you're ready for production, [install on Kubernetes](kubernetes.md) or [run the containers](containers.md). The trial's database isn't carried over.
