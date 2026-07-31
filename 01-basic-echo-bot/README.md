# 01 — Basic Echo Bot

The smallest possible agent in this stack: a Matrix bot that **echoes back** whatever
you say to it. No LLM, no async, no persistence. Start here to understand the wiring
before any intelligence is added.

## What this example teaches

- How a Ruby agent is launched by **Falcon** from `service.rb`, which loads the three
  core services in `containers/agent/_common/falcon.rb`:
  - **`agent2agent`** (`:4000`) — the A2A protocol endpoint (`containers/agent/config.ru`).
  - **`matrix-appservice`** (`:5000`) — the Matrix bot (`containers/agent/_common/appservice.ru`)
    that auto-joins invited rooms and forwards each message to the A2A endpoint.
  - **`supervisor`** — memory + health monitors (`/healthz` on `:8080`).
- The **synchronous** A2A response: the handler in `containers/agent/config.ru` immediately
  returns `TASK_STATE_COMPLETED` with an artifact of `"Echo: <your text>"`, and the
  appservice relays that straight back into the room.
- How the whole stack runs as **Kubernetes manifests on a disposable k3s cluster**:
  docker compose boots only k3s and a local image registry; everything else — Synapse
  (via Element's [matrix-stack Helm chart](https://github.com/element-hq/ess-helm)),
  FluffyChat, the agent, and the demo bootstrap — is declared in Ruby with
  [`kube_cluster`](https://rubygems.org/gems/kube_cluster) and applied with `kubectl`.

Because the reply is synchronous, there is **no Ollama, no session volume, and no push
notification** — those arrive in example 02.

## Layout

```
docker-compose.yml     k3s + image registry — nothing else
registries.yaml        lets k3s pull from the compose registry
manifests.rb           entry point: renders every Kubernetes resource to YAML
manifests/             one file per concern: matrix_stack, fluffychat, agent, bootstrap
containers/agent/      the agent app (its own copy of _common/)
containers/bootstrap/  registers @demo:localhost and opens the DM with the agent
bin/build              build + push the agent and bootstrap images
bin/dev                boot the cluster, render manifests, kubectl apply
bin/test-cluster       TAP integration tests, including a full echo round-trip
```

## Run it

```bash
bin/dev      # boots k3s, renders manifests.rb, applies everything
bin/build    # builds the agent + bootstrap images into the local registry
```

(The first `bin/dev` needs `bundle install` once, for the `kube_cluster` gem.)

Then open <https://localhost/> (self-signed cert — accept the warning), log in as
`@demo:localhost` / `demo`, and open the DM with **@echo:localhost** that the bootstrap
Job created. Every message comes back as `Echo: <text>`.

Already have a cluster on 6443? `K3S_API_PORT=6543 bin/dev`.

Poke at the cluster: `export KUBECONFIG=$PWD/kubeconfig.yaml && kubectl get pods`.

Verify everything: `bin/test-cluster` (TAP output, ends with a real message round-trip).

Full reset: `docker compose down -v` (the cluster is disposable; `bin/dev` rebuilds it).

> Run only one example at a time — they all bind the same host ports (443, 6443, 5000).
