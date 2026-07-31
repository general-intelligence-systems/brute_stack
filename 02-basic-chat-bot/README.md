# 02 — Basic Chat Bot

Builds on [01](../01-basic-echo-bot) by replacing the canned echo with a **real LLM
reply** from a local Ollama model. This is where the agent stops being synchronous and
gains the three behaviours that make a real chat agent work: async responses, session
persistence, and a steering queue.

## What this example adds over 01

- **Ollama-backed generation** — `containers/agent/config.ru` uses the `brute` gem,
  points `Brute.config.ollama_api_base` at the new `ollama` Deployment, and generates
  replies with `qwen2.5:0.5b`. `manifests/ollama.rb` adds the Deployment, a PVC for the
  model store, and a one-shot Job that pulls the warm-up model through the server.
- **Async push responses** — the A2A handler returns `TASK_STATE_SUBMITTED` *immediately*
  and runs the LLM call in a background `Async` task. When it finishes it POSTs the
  artifact to the appservice's `/_a2a/push` endpoint, which relays it into the room. So
  the flow is now fire-and-forget **plus a callback**, not request/response.
- **Persistent sessions** — each conversation is a `Brute::Session` saved under
  `/app/sessions/<room_id>` on the `chat-sessions` PVC, so history survives pod restarts.
- **Steering queue** — the inline `SteeringCheck` middleware (top of
  `containers/agent/config.ru`) lets you fire several messages while one generation is in
  flight; they're drained into the next turn instead of spawning concurrent generations
  per room.

Still **no heartbeat** — that's example 03.

## Run it

```bash
bin/dev      # boots k3s, renders manifests.rb, applies everything
bin/build    # builds the agent + bootstrap images into the local registry
```

First boot pulls the model layer, so give Ollama a minute. Open <https://localhost/>
(accept the self-signed cert), log in as `@demo:localhost` / `demo`, and DM
**@chat:localhost**.

Try:
- Send a question → a generated reply arrives a few seconds later (the push path).
- Fire two messages quickly → they batch into a single reply (the steering queue).
- `kubectl delete pod -l app=chat` → prior history is still there
  (the `chat-sessions` PVC).

Ports taken? `K3S_API_PORT=6543 HTTPS_PORT=8443 bin/dev` (see 01's README).

Verify everything: `bin/test-cluster` — TAP output ending with a real LLM round-trip.

Full reset (drops sessions + model cache): `docker compose down -v`.

## Swapping the model

`qwen2.5:0.5b` is tiny — fine for verifying the wiring. For real conversation pull
something bigger into the running Ollama and update both ends:

```bash
export KUBECONFIG=$PWD/kubeconfig.yaml
kubectl exec deploy/ollama -- ollama pull llama3.2
```

Then change the model name in `containers/agent/config.ru` and `OLLAMA_MODEL` in
`manifests/ollama.rb`, and `bin/build && bin/dev`.

> Run only one example at a time — they all bind the same host ports (443, 6443, 5000).
