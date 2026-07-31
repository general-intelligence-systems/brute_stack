# brute_stack

A local, self-contained Matrix + LLM agent stack, taught as a **progression of standalone
examples**. Each numbered folder is a complete, independently runnable stack that adds one
step of complexity over the previous one. Start at 01 and work up.

| Example | What it adds | Agent |
|---------|--------------|-------|
| [`01-basic-echo-bot/`](01-basic-echo-bot) | The wiring: a Matrix bot that echoes you back. No LLM, synchronous replies. | `@echo:localhost` |
| [`02-basic-chat-bot/`](02-basic-chat-bot) | A real Ollama LLM, async push responses, persistent sessions, steering queue. | `@chat:localhost` |
| [`03-heartbeat/`](03-heartbeat) | A periodic heartbeat (`SOUL.md`) so the agent acts proactively, not just on reply. | `@brute:localhost` |

## Run an example

Each folder is **its own disposable Kubernetes cluster**: `docker compose` boots only a
single-node [k3s](https://k3s.io) and a local image registry. Everything else — Synapse
(via Element's [matrix-stack Helm chart](https://github.com/element-hq/ess-helm)),
FluffyChat, Ollama, the agent, the demo bootstrap — is declared in Ruby with the
[`kube_cluster`](https://rubygems.org/gems/kube_cluster) DSL and applied with `kubectl`.

```sh
cd 01-basic-echo-bot
bundle install   # once — the manifest-rendering gem
bin/dev          # boot k3s, render manifests.rb, kubectl apply
bin/build        # build + push the agent and bootstrap images
```

Then open <https://localhost>, accept the self-signed cert, and sign in:

- **Username:** `@demo:localhost`
- **Password:** `demo`

A DM with the example's agent is created automatically. Verify the whole stack with
`bin/test-cluster` (TAP, ends with a real message round-trip). Full reset:
`docker compose down -v`.

> **Run only one example at a time** — they all bind the same host ports (443, 6443,
> 5000). Ports already taken? `K3S_API_PORT=6543 HTTPS_PORT=8443 bin/dev`.

## Poking at a cluster

```sh
export KUBECONFIG=$PWD/kubeconfig.yaml
kubectl get pods                 # the whole stack
kubectl logs -f deploy/echo      # the agent (echo/chat/brute per example)
kubectl get helmchart -A         # the matrix-stack chart install
```

## Swapping the LLM model (examples 02 and 03)

The stack pulls `qwen2.5:0.5b` on first boot so everything just works — a tiny model,
fine for verifying the wiring but not much use for real conversation. For something
better, pull it into the running Ollama and point the agent at it:

```sh
export KUBECONFIG=$PWD/kubeconfig.yaml
kubectl exec deploy/ollama -- ollama pull llama3.2
```

Then change the `model:` in that example's `containers/agent/config.ru` to
`"llama3.2:latest"` and `bin/build`.

## How it works

See [AGENTS.md](AGENTS.md) for the architecture: the Kubernetes layer (matrix-stack
HelmChart, appservice registration ConfigMaps, the local registry), the per-agent Falcon
process model (A2A endpoint + Matrix appservice + supervisor), the A2A ⇄ Matrix message
flow, the steering queue, and the heartbeat.
