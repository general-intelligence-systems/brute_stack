# frozen_string_literal: true
#
# The brute agent: its appservice registration, its Deployment/Service, and
# the session store. On top of 02's async chat, service.rb also loads
# _common/heartbeat.rb, which periodically renders SOUL.md into a prompt and
# relays anything other than HEARTBEAT_OK into the user's DM — so the agent
# can act proactively, not just reply. The heartbeat runs inside the agent
# pod; it needs no extra Kubernetes resources.
#
# The registration ConfigMap is handed to Synapse via `synapse.appservices`
# in manifests/matrix_stack.rb — the tokens here must match the ones the
# agent process gets via env. Both are committed in plaintext because this
# stack is local-only.

AS_TOKEN = "dc7c02c16b69ad43c09113eaaca8f461b6bac41b018e96ce5a84100940988465"
HS_TOKEN = "7f641d9ea6752b6d8f9aa5bed25d901792f70a26f41e364c319807a4dc77cfc9"

AgentRegistration = ConfigMap.new(name: "brute-registration") {
  self.data = {
    "registration.yaml" => <<~YAML,
      id: agent-brute
      url: "http://brute:5000"
      as_token: "#{AS_TOKEN}"
      hs_token: "#{HS_TOKEN}"
      sender_localpart: brute
      namespaces:
        users:
          - exclusive: true
            regex: "@brute:localhost"
        rooms: []
        aliases: []
      rate_limited: false
      push_ephemeral: false
    YAML
  }
}

AgentSessions = PersistentVolumeClaim.new(name: "brute-sessions", storage: "1Gi")

AgentManifest = Manifest.new(
  AgentRegistration,
  AgentSessions,

  DeploymentWithService.new(
    name: "brute",
    image: "registry:5000/brute:latest",
    port: 4000,
    service_port: [4000, 5000, 8080], # A2A, Matrix appservice, health
    env: {
      "AGENT_NAME"         => "brute",
      "AS_TOKEN"           => AS_TOKEN,
      "HS_TOKEN"           => HS_TOKEN,
      "HOMESERVER_ADDRESS" => "http://matrix-stack-synapse:8008",
      "HOMESERVER_DOMAIN"  => "localhost",
      "OLLAMA_API_BASE"    => "http://ollama:11434/v1",
    },
    volume_mounts: {
      "/app/sessions" => AgentSessions,
    },
  ),
)
