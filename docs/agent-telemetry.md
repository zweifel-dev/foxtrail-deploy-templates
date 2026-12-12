# Agent telemetry

Agent telemetry is optional: Foxtrail works from git, pull requests and tickets alone. With it, Foxtrail also knows which agent made a change, what the run cost and which commits it made.

There are three ways to send it. Pick the first that fits:

1. **The Foxtrail SDK**, for programs built on an agent framework (Claude Agent SDK, Strands, LangChain and LangGraph, OpenAI Agents SDK, Vercel AI SDK, Mastra and others) and for Claude Code run from scripts or CI. `pip install foxtrail-sdk` or `npm install foxtrail-sdk`, set `FOXTRAIL_URL` and `FOXTRAIL_TOKEN`, add one line. It needs no OpenTelemetry knowledge, joins any OpenTelemetry setup you already have, and sends only structural fields. See the [developer guide](https://foxtrail.tech/docs/developers/overview) for Python, TypeScript and Claude Code.
2. **Standard OpenTelemetry settings**, for tools that already export OTLP and can reach Foxtrail directly (below).
3. **The OpenTelemetry Collector in these templates**, when the same telemetry should also go to an observability tool you already use, such as Datadog or New Relic (below).

All three need an ingestion token: in Foxtrail, an administrator opens Integrations > Agent telemetry, switches it on and creates a token. No license key is involved. Foxtrail's own guide is [Send agent telemetry](https://foxtrail.tech/docs/delivery/agent-telemetry).

## The intake

Foxtrail takes your coding agents' OpenTelemetry traces and logs at `<your public URL>/api/otel` (OTLP over HTTP, protobuf or JSON, optionally gzip, at most 5 MB per request after decompression; no gRPC), with an ingestion token as the bearer token.

## Sending directly

Agents that can reach Foxtrail's address may send to it directly, with the standard OpenTelemetry settings:

```sh
OTEL_EXPORTER_OTLP_ENDPOINT=https://foxtrail.acme.example.com/api/otel
OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
OTEL_EXPORTER_OTLP_HEADERS="Authorization=Bearer <ingestion token>"
```

## The Collector

The Collector is for sending the same telemetry to a second tool as well, such as the observability tool you already pay for. The three files in `collector/` are complete Collector configurations, checked against `otel/opentelemetry-collector-contrib:0.166.0`:

- `foxtrail.yaml`: traces and logs to Foxtrail only. Foxtrail answers metrics but stores none, so this file has no metrics pipeline; turn your agents' metrics export off, or use one of the other two files.
- `foxtrail-datadog.yaml`: the same, plus traces, logs and metrics to Datadog through the collector-contrib `datadog` exporter and connector. Datadog also accepts OTLP directly (the `otlphttp` exporter to `https://otlp.<your site>` with a `dd-api-key` header), which Datadog now recommends for new Collectors; switch to that if you prefer.
- `foxtrail-newrelic.yaml`: the same, plus traces, logs and metrics to New Relic over OTLP.

To set it up:

1. Start Foxtrail. As an administrator, open Integrations > Agent telemetry and create an ingestion token.
2. Store it as `FOXTRAIL_OTEL_TOKEN` in the Collector's secret (with the vendor key), and switch the Collector on: `values-collector.yaml` on EKS, `collector_enabled = true` on ECS, `docker compose --profile collector up -d` in the trial (choose the file with `COLLECTOR_CONFIG_FILE`).
3. Restart the Collector after changing its secret (`kubectl rollout restart deploy/foxtrail-collector -n foxtrail` on EKS; a new deployment of the service on ECS).
4. Point your agents at the Collector with the settings above, using its address: `http://foxtrail-collector.<namespace>:4318` on EKS, `http://collector.<namespace>:4318` on ECS (the `collector_otlp_http_endpoint` output), `http://localhost:4318` in the trial. gRPC is on 4317.

Privacy: the vendor pipelines delete prompt text, tool inputs and user identifiers before anything leaves for Datadog or New Relic (`prompt`, `tool_parameters`, `tool_input`, `user.email`, `user.id`, `user.account_uuid`, `gen_ai.input.messages`, `gen_ai.output.messages`, `gen_ai.system_instructions`, `enduser.id`). This is a starting list: review it against what your agents send before you switch the Collector on. Foxtrail's own pipeline keeps those attributes, because Foxtrail needs the git commit details in tool results; it drops everything else when the telemetry arrives.

The Collector on EKS and ECS sends to Foxtrail's public address rather than the in-cluster Service, because Foxtrail accepts only its public host name. In the Compose trial it sends to `http://app:8000`, a host name the trial's Foxtrail also accepts.
