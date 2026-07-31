# frozen_string_literal: true
#
# FluffyChat web client, served on https://localhost/. The stock image is
# configured with a single ConfigMap-mounted config.json pointing it at the
# homeserver; Synapse's real client URL is discovered via /.well-known/matrix.

require "json"

FluffyChatConfig = ConfigMap.new(name: "fluffychat-config") {
  self.data = {
    "config.json" => JSON.pretty_generate(
      "default_homeserver" => "https://localhost",
    ),
  }
}

FluffyChatManifest = Manifest.new(
  FluffyChatConfig,

  DeploymentWithService.new(
    name: "fluffychat",
    image: "ghcr.io/etkecc/fluffychat-web:v2.5.1",
    port: 8080,
    volume_mounts: {
      "/home/sws/public/config.json" => FluffyChatConfig.key("config.json"),
    },
  ),

  Kube::Cluster["Ingress"].new {
    metadata.name = "fluffychat"
    metadata.labels = { "app" => "fluffychat" }
    spec.ingressClassName = "traefik"
    spec.rules = [{
      host: "localhost",
      http: {
        paths: [{
          path: "/",
          pathType: "Prefix",
          backend: {
            service: { name: "fluffychat", port: { number: 8080 } },
          },
        }],
      },
    }]
    spec.tls = [{ hosts: ["localhost"] }]
  },
)
