# Agent telemetry

Optional. With it, Foxtrail knows which agent made a change, what the run cost and which commits it made.

First create an ingestion token: in Foxtrail, an administrator opens **Integrations > Agent telemetry**, turns it on and creates one. No license key is involved. See also Foxtrail's guide [Send agent telemetry](https://foxtrail.tech/docs/delivery/agent-telemetry).

Foxtrail takes traces and logs at `<your public URL>/api/otel`: OTLP over HTTP (protobuf or JSON, optionally gzip, at most 5 MB per request after decompression, no gRPC), with the token as the bearer token.

## The Foxtrail SDK

For agent frameworks (Claude Agent SDK, Strands, LangChain and LangGraph, OpenAI Agents SDK, Vercel AI SDK, Mastra and others) and Claude Code run from scripts or CI. Install `foxtrail-sdk` with pip or npm, set `FOXTRAIL_URL` and `FOXTRAIL_TOKEN`, and add one line. It sends only structural fields. See the [developer guide](https://foxtrail.tech/docs/developers/overview).

## Send directly

For tools that already export OTLP:

```sh
OTEL_EXPORTER_OTLP_ENDPOINT=https://foxtrail.acme.example.com/api/otel
OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
OTEL_EXPORTER_OTLP_HEADERS="Authorization=Bearer <ingestion token>"
```

## The Collector

Use it to send the same telemetry to Datadog or New Relic as well. The files in `collector/` are complete configurations for `otel/opentelemetry-collector-contrib:0.166.0`:

| File | Sends |
| --- | --- |
| `foxtrail.yaml` | Traces and logs to Foxtrail. No metrics: turn your agents' metrics export off, or use another file. |
| `foxtrail-datadog.yaml` | The same, plus traces, logs and metrics to Datadog (`datadog` exporter and connector). Datadog also accepts OTLP directly (`otlphttp` to `https://otlp.<your site>` with a `dd-api-key` header). |
| `foxtrail-newrelic.yaml` | The same, plus traces, logs and metrics to New Relic over OTLP. |

1. Store the token as `FOXTRAIL_OTEL_TOKEN` in the Collector's secret, with the vendor key ([Collector settings](configuration.md#collector)).
2. Turn the Collector on:
   - Helm chart: `collector.enabled: true` and `collector.config`, with the Secret `foxtrail-collector`.
   - Compose: set the token and `COLLECTOR_CONFIG_FILE` in `.env`, then run `docker compose --profile collector up -d`.
3. Restart the Collector after changing its secret: `kubectl rollout restart -n foxtrail deploy/foxtrail-collector`.
4. Point your agents at `http://foxtrail-collector.<namespace>:4318` (Helm chart) or `http://localhost:4318` (Compose). gRPC is on 4317.

> **Privacy.** The Datadog and New Relic pipelines delete `prompt`, `tool_parameters`, `tool_input`, `user.email`, `user.id`, `user.account_uuid`, `gen_ai.input.messages`, `gen_ai.output.messages`, `gen_ai.system_instructions` and `enduser.id` before sending. Review this list against what your agents send. Foxtrail's own pipeline keeps them, because Foxtrail reads commit details from tool results, and drops the rest on arrival.
