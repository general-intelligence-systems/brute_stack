# frozen_string_literal: true
#
# The chat agent: its appservice registration, its Deployment/Service, and
# the session store. Unlike echo, this agent answers asynchronously — the
# LLM call runs in a background task that pushes the reply back through the
# appservice — and persists conversation history per room under
# /app/sessions/<context_id>.
#
# The registration ConfigMap is handed to Synapse via `synapse.appservices`
# in manifests/matrix_stack.rb — the tokens here must match the ones the
# agent process gets via env. Both are committed in plaintext because this
# stack is local-only.

AS_TOKEN = "4f5a23026073ffa4e7cb847f8691e1d87968bebf8f452bb7010779e8e08351c5"
HS_TOKEN = "2e6dc5846d07cfdd5acadb992440d252e9c63bb6a3734ee2aefbc064bda5ffcc"

AgentRegistration = ConfigMap.new(name: "chat-registration") {
  self.data = {
    "registration.yaml" => <<~YAML,
      id: agent-chat
      url: "http://chat:5000"
      as_token: "#{AS_TOKEN}"
      hs_token: "#{HS_TOKEN}"
      sender_localpart: chat
      namespaces:
        users:
          - exclusive: true
            regex: "@chat:localhost"
        rooms: []
        aliases: []
      rate_limited: false
      push_ephemeral: false
    YAML
  }
}

AgentSessions = PersistentVolumeClaim.new(name: "chat-sessions", storage: "1Gi")

AgentManifest = Manifest.new(
  AgentRegistration,
  AgentSessions,

  DeploymentWithService.new(
    name: "chat",
    image: "registry:5000/chat:latest",
    port: 4000,
    service_port: [4000, 5000, 8080], # A2A, Matrix appservice, health
    env: {
      "AGENT_NAME"         => "chat",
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
