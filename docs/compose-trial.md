# Try Foxtrail on one machine

A trial on one machine with Docker Compose, from the `compose` folder. You still need a GitHub App ([Prerequisites](prerequisites.md#github-app)) and a [license key](license-key.md). It is not a production install: everything runs on that one machine, with its own database and no backups.

```sh
cd compose
cp .env.example .env              # then replace every value
# put github-app.pem and license.key in secrets/ (see secrets/README.md)
docker compose up -d --wait
```

Open http://localhost:8000. Foxtrail is published on this machine only (`127.0.0.1:8000`).

To serve other machines over HTTPS, set `FOXTRAIL_HOST` and `FOXTRAIL_PUBLIC_URL=https://<FOXTRAIL_HOST>` in `.env` and add the `https` profile: `docker compose --profile https up -d`. Caddy gets a Let's Encrypt certificate when the name resolves to this machine and ports 80 and 443 are reachable from the internet; set `FOXTRAIL_TLS=internal` to use Caddy's own certificate authority for a private name instead.

Stop and start with `docker compose stop` and `docker compose start`. `docker compose down -v` deletes everything, the database included.

Next, in Foxtrail: [connect GitHub, Jira and your other tools](https://foxtrail.tech/docs/administration/integrations), [give people access](https://foxtrail.tech/docs/administration/users-and-roles), and have each engineer [set up their AI tool](https://foxtrail.tech/docs/get-started/connect-claude-code).

When you're ready for production, move to [EKS](eks.md) or [ECS](ecs.md). The trial's database isn't carried over.
