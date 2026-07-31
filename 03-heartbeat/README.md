# 03 — Heartbeat

Builds on [02](../02-basic-chat-bot) by adding a **heartbeat**: a periodic, self-directed
tick that lets the agent act *proactively* instead of only replying when spoken to. This
is the full agent (the one the project calls `brute`).

## What this example adds over 02

- **A heartbeat service** — `containers/agent/service.rb` now loads
  `containers/agent/_common/heartbeat.rb` in addition to `falcon.rb`. Every `interval`
  seconds (default 30s) it sends a synthetic message to the agent's own A2A endpoint with
  `context_id: "heartbeat"`.
- **A soul** — `containers/agent/SOUL.md` is interpolated into the heartbeat prompt. The
  agent is asked to review whether anything needs attention; if not, it replies with the
  sentinel `HEARTBEAT_OK` and nothing is sent to the user.
- **Proactive delivery** — when the heartbeat produces real output, it's POSTed to the
  appservice's `/_heartbeat/notify` endpoint (restored in this example's `appservice.ru`),
  which finds the user's DM room and posts the message — unprompted.
- **Heartbeat-aware handler** — `containers/agent/config.ru` special-cases
  `context_id == "heartbeat"` (a separate `HEARTBEAT_LOCK`, skipped while a normal turn
  is running, responds synchronously) on top of the async chat path from example 02. It
  imports `SteeringCheck` from `_common/` rather than inlining it.

The heartbeat runs *inside* the agent pod — example 03 needs no extra Kubernetes
resources over 02, just the extra service in `service.rb`.

## Run it

```bash
bin/dev      # boots k3s, renders manifests.rb, applies everything
bin/build    # builds the agent + bootstrap images into the local registry
```

Open <https://localhost/> (accept the self-signed cert), log in as `@demo:localhost` /
`demo`, and DM **@brute:localhost**.

Try:
- Chat normally — it behaves like example 02.
- Then leave it idle and watch the heartbeat tick:
  ```bash
  export KUBECONFIG=$PWD/kubeconfig.yaml
  kubectl logs -f deploy/brute
  ```
  Every ~30s you'll see a heartbeat run — `HEARTBEAT_OK` when there's nothing to say,
  otherwise a proactive notice routed back to your DM.
- Edit `containers/agent/SOUL.md`, then `bin/build` to change what the agent
  proactively does.

Ports taken? `K3S_API_PORT=6543 HTTPS_PORT=8443 bin/dev` (see 01's README).

Verify everything: `bin/test-cluster` — TAP output ending with a real LLM round-trip.

Full reset: `docker compose down -v`.

> Run only one example at a time — they all bind the same host ports (443, 6443, 5000).
