# frozen_string_literal: true
#
# Everything the echo example runs inside its k3s cluster: the Element
# matrix-stack Helm chart (Synapse + Postgres + well-known delegation),
# FluffyChat as the web client, the echo agent, and the demo bootstrap Job.
#
# Rendered by bin/dev: `bundle exec ruby manifests.rb > manifests/build/resources.yaml`

require "bundler/setup"
require "kube/cluster"
require "kube/cluster/standard/config_map"
require "kube/cluster/standard/deployment_with_service"
require "kube/cluster/standard/job"

include Kube::Cluster
include Kube::Cluster::Standard

require_relative "manifests/agent"
require_relative "manifests/matrix_stack"
require_relative "manifests/fluffychat"
require_relative "manifests/bootstrap"

# -- Manifest ------------------------------------------------------------------

EchoManifest = Manifest.new(
  AgentManifest,
  MatrixStackManifest,
  FluffyChatManifest,
  BootstrapManifest,
)

# -- Stack ---------------------------------------------------------------------

Middleware::Stack.new do
  run EchoManifest
end
