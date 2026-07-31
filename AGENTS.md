# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A teaching repo for building a local, self-contained "skynet" stack: a Matrix homeserver (Synapse) wired to LLM-backed chat agents written in Ruby. Users chat via the FluffyChat web client; messages get bridged into agents that respond — either with canned text or via Ollama-hosted models.

Instead of one monolithic stack, the repo is a **progression of standalone examples**, each in a numbered folder that gets one step more complex:

- **`01-basic-echo-bot/`** — the wiring only: a Matrix bot that echoes your messages back. No LLM, synchronous responses.
- **`02-basic-chat-bot/`** — adds a real Ollama LLM, async push-notification responses, persistent `Brute::Session` history, and a per-room steering queue.
- **`03-heartbeat/`** — adds a periodic heartbeat (`SOUL.md` + `_common/heartbeat.rb`) so the agent can act proactively, not just reply.

Each example is **its own disposable Kubernetes cluster**: `docker-compose.yml` boots only a single-node k3s and a local image registry; everything else — Synapse (via Element's [matrix-stack Helm chart](https://github.com/element-hq/ess-helm)), FluffyChat, Ollama, the agent, and the demo bootstrap — is declared as Ruby manifests with the [`kube_cluster`](https://rubygems.org/gems/kube_cluster) DSL (the same one used for the kremlin cluster) and applied with `kubectl`. You can read one folder top to bottom, and the progression is visible by diffing folder N against N+1. `00-k3s/` is an untracked scratchpad prototype; `kubernetes/` and `bin/` are reserved placeholders, and the GitHub workflow is a stub.

## Per-example layout

```
docker-compose.yml     k3s + registry:2 — nothing else
registries.yaml        k3s mirror config so the cluster pulls registry:5000/* from the compose registry
kubelet.config         relaxed disk-eviction thresholds (dev machines run full disks)
manifests.rb           entry point — requires manifests/*, one Manifest, one Middleware::Stack `run`
manifests/             agent.rb (registration ConfigMap + DeploymentWithService), matrix_stack.rb
                       (HelmChart), fluffychat.rb, ollama.rb (02/03), bootstrap.rb (Job)
containers/agent/      the agent app + its own copy of _common/ (was ./agent)
containers/bootstrap/  idempotent demo-user/room bootstrap (state lives in Synapse, not a volume)
bin/build              docker build + push agent/bootstrap images to localhost:5000, restart deployment
bin/dev                compose up, wait for kubeconfig + API, render manifests.rb → manifests/build/,
                       delete the immutable bootstrap Job, kubectl apply --server-side
bin/test-cluster       TAP integration tests ending in a real message round-trip
kubeconfig.yaml        written by k3s into the folder (gitignored, as is manifests/build/)
```

## Bring an example up

Work inside one example folder. **Run only one at a time** — they all bind the same host ports (443, 6443, 5000).

```bash
cd 03-heartbeat
bundle install                # once — the kube_cluster gem for rendering manifests
bin/dev                       # boots k3s, renders + applies all manifests
bin/build                     # builds agent + bootstrap images into the local registry
export KUBECONFIG=$PWD/kubeconfig.yaml
kubectl get pods              # watch it come up; first boot pulls the chart + images
kubectl logs -f deploy/brute  # follow the agent (deployment name = brute/chat/echo per folder)
bin/test-cluster              # TAP: chart up, agent up, bootstrap done, round-trip works
docker compose down -v        # full reset; -v matters — k3s state lives in anonymous volumes,
                              # so a plain `up --force-recreate` resurrects the old cluster
```

If the host ports are taken (another k3s on 6443, something on 443): `K3S_API_PORT=6543 HTTPS_PORT=8443 bin/dev` — all the bin/ scripts honour both vars.

The web UI is at `https://localhost/` (Traefik's self-signed cert). One origin serves everything, like the old nginx proxy did: `/_matrix` and `/_synapse` route to Synapse, `/.well-known/matrix` to the chart's delegation server, `/` to FluffyChat. In-cluster addresses: Synapse client API `http://matrix-stack-synapse:8008`, Ollama `http://ollama:11434`, the agent's appservice `http://<name>:5000`. The agent exposes 3 ports: A2A server (4000), Matrix appservice (5000), health endpoints (8080). The chat and heartbeat examples persist sessions on a `<name>-sessions` PVC at `/app/sessions/<context_id>`, and Ollama keeps models on the `ollama-data` PVC.

## Dev shell (Ruby work)

A Nix flake + direnv at the repo root provides Ruby 3.4 and a kubeconfig-aware `kubectl`:

```bash
direnv allow                    # first time only — `.envrc` does `use flake`
```

Inside an example's `containers/agent/` dir you can `bundle install` and `bundle exec falcon host service.rb` to run it locally (needs Synapse + Ollama reachable). The only test harness is each example's `bin/test-cluster`; there is no linter or formatter wired up — don't invent commands for them.

## Architecture

### The Kubernetes layer

Each example's `manifests.rb` follows the kremlin manifest style (see `~/infra/kremlin/MANIFEST_STYLE_GUIDE.md`): requires at the top, shared resources as constants, one `Manifest.new(...)`, one `Middleware::Stack` with one `run`. Conventions that matter here:

- **The matrix-stack HelmChart** (`manifests/matrix_stack.rb`) is a `helm.cattle.io/v1 HelmChart` resource in `kube-system`; k3s's built-in helm-controller fetches the OCI chart and installs Synapse + chart-managed Postgres + well-known delegation into `default`. Element Web, Element Admin, MAS, and Matrix RTC are explicitly disabled — FluffyChat is the client and Synapse handles auth.
- **Appservice registrations** are ConfigMaps (`<name>-registration`) referenced by the chart's `synapse.appservices` value. The AS/HS tokens in the ConfigMap must match the agent Deployment's env exactly.
- **Synapse extras** go through the chart's `synapse.additional` value (e.g. `enable_registration`). Don't set `registration_shared_secret` there — the chart's initSecrets Job generates one into the `matrix-stack-generated` Secret, and the bootstrap Job reads it back out via `secretKeyRef`.
- **Agent images** are referenced as `registry:5000/<name>:latest`; `registries.yaml` maps that to the compose registry. `bin/build` pushes from the host as `localhost:5000/...` and bounces the deployment.
- The bootstrap Job re-runs on every `bin/dev` (Jobs are immutable, so it deletes + recreates); `containers/bootstrap/bootstrap.sh` is idempotent by querying Synapse for the existing user/rooms.
- Known `kube_cluster` 0.17 quirk: `DeploymentWithService`'s `limits`/`probes` block DSL silently no-ops (`rebuild` returns a new object that gets discarded) — don't use it until fixed upstream.

### Per-agent process model

Each example's `containers/agent/` is a Ruby app launched by **Falcon** via a `service.rb` file. This file loads the agent's own copy of `_common/falcon.rb` (which defines the three core services) and, in `03-heartbeat`, also loads `_common/heartbeat.rb` to add a periodic heartbeat service. Falcon's `Async::Service::Supervisor` runs the declared services in one container:

1. **`agent2agent`** (`:4000`) — Rack app from the agent's `config.ru`. Implements the A2A protocol (`A2A::Agent` + `A2A::Server`) and is what actually talks to the LLM (in 02/03).
2. **`matrix-appservice`** (`:5000`) — Rack app from `_common/appservice.ru`. Runs an `Async::Matrix::ApplicationService` bot that:
   - auto-joins rooms it's invited to,
   - forwards each incoming `m.room.message` to the agent's local A2A endpoint as a `SendMessage` request,
   - exposes `/_a2a/push` to receive async task-completion push notifications and relays the artifact back into the Matrix room as a notice,
   - in `03-heartbeat` only, also exposes `/_heartbeat/notify` to relay proactive heartbeat output into the user's DM room.
3. **`supervisor`** — runs a `MemoryMonitor` (kills workers over `MEMORY_LIMIT_PER_WORKER` / `MEMORY_LIMIT_TOTAL`) and `HealthMonitor` from `_common/health_monitor.rb`, which serves `/healthz`, `/livez`, `/readyz`, `/statusz` on `:8080`. Health is "any worker registered" — it does not probe the workers themselves.

The split matters: a Matrix message arriving on `:5000` becomes an HTTP A2A call to `:4000` (same container, loopback).

### The progression (echo → chat → heartbeat)

- **01 echo** (`containers/agent/config.ru`) responds **synchronously**: the handler returns `TASK_STATE_COMPLETED` with an `"Echo: <text>"` artifact, which the appservice relays inline. No Ollama, no sessions, no steering, no push. Its `_common/appservice.ru` has the `/_heartbeat/notify` handler stripped out.
- **02 chat** (`containers/agent/config.ru`) uses the `brute` and `ruby_llm` gems with Ollama (`qwen2.5:0.5b`; `Brute.config.ollama_api_base` comes from `OLLAMA_API_BASE`). The A2A handler returns `TASK_STATE_SUBMITTED` immediately and runs the LLM in a background `Async` task that POSTs the result to the appservice's `/_a2a/push` — so the appservice flow is fire-and-forget **plus a callback**, not request/response. Sessions persist to `/app/sessions/<context_id>` via `Brute::Session`. `SteeringCheck` is **inlined** at the top of this `config.ru`. The Ollama model is pulled by the `ollama-pull-model` Job through the running server (no longer baked into an image).
- **03 heartbeat** (`containers/agent/config.ru`) is 02 plus a `context_id == "heartbeat"` branch (its own `HEARTBEAT_LOCK`, responds synchronously, skipped while a normal turn is running). `service.rb` additionally loads `_common/heartbeat.rb`, which every `interval` seconds renders `SOUL.md` into a prompt, sends it to the agent, and — unless the reply is the sentinel `HEARTBEAT_OK` — POSTs it to `/_heartbeat/notify`. Here `SteeringCheck` is **imported** from `_common/steering_check.rb`.

**Per-context steering queue (`STEERING_QUEUE` + `LOCK` + `RUNNING`)**: while one `context_id` (= Matrix room) has an in-flight LLM call, additional incoming messages are appended to a queue keyed by `context_id`. The `SteeringCheck` Rack middleware drains that queue into the LLM env's `:messages` before the next turn, so a user can "interrupt and add more" without spawning concurrent generations per room. Don't refactor this away — it's the concurrency model for 02 and 03.

### `_common/` is inlined per example

Each example carries its **own copy** of just the `_common` files it needs (`falcon.rb`, `appservice.ru`, `health_monitor.rb`, plus `heartbeat.rb` + `steering_check.rb` in 03). There is no cross-example sharing — editing `01-basic-echo-bot/containers/agent/_common/appservice.ru` affects only example 01. The same goes for the manifests and bin/ scripts. This duplication is deliberate: it keeps each folder readable and runnable on its own.

## Local-dev secrets

`AS_TOKEN` / `HS_TOKEN` are committed in plaintext because this stack is local-only; don't treat their presence as a leak to fix, but don't reuse them anywhere that isn't this local stack. Everything else (registration shared secret, macaroon, signing key, Postgres passwords) is generated inside each cluster by the chart's initSecrets Job, and TLS is Traefik's default self-signed certificate — none of it is committed.
