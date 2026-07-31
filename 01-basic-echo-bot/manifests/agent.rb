# frozen_string_literal: true
#
# The echo agent: its appservice registration and its Deployment/Service.
#
# The registration ConfigMap is handed to Synapse via `synapse.appservices`
# in manifests/matrix_stack.rb — the tokens here must match the ones the
# agent process gets via env. Both are committed in plaintext because this
# stack is local-only.

AS_TOKEN = "4b6a331886e4a0ab10ccc81a49ed143d50526f0ba1e4fd7f96c0dd9f703b142f"
HS_TOKEN = "6e50f4b844d3bda357c1862748bd6397acac5995c3200e59a784b600e7cf85b3"

AgentRegistration = ConfigMap.new(name: "echo-registration") {
  self.data = {
    "registration.yaml" => <<~YAML,
      id: agent-echo
      url: "http://echo:5000"
      as_token: "#{AS_TOKEN}"
      hs_token: "#{HS_TOKEN}"
      sender_localpart: echo
      namespaces:
        users:
          - exclusive: true
            regex: "@echo:localhost"
        rooms: []
        aliases: []
      rate_limited: false
      push_ephemeral: false
    YAML
  }
}

AgentManifest = Manifest.new(
  AgentRegistration,

  DeploymentWithService.new(
    name: "echo",
    image: "registry:5000/echo:latest",
    port: 4000,
    service_port: [4000, 5000, 8080], # A2A, Matrix appservice, health
    env: {
      "AGENT_NAME"         => "echo",
      "AS_TOKEN"           => AS_TOKEN,
      "HS_TOKEN"           => HS_TOKEN,
      "HOMESERVER_ADDRESS" => "http://matrix-stack-synapse:8008",
      "HOMESERVER_DOMAIN"  => "localhost",
    },
  ),
)
