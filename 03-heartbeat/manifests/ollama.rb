# frozen_string_literal: true
#
# Ollama serving the LLM, with a PVC for its model store and a one-shot Job
# that pulls the warm-up model through the running server (the compose-era
# Dockerfile baked the model in at build time; here the Job retries until
# the server is up, so plain `kubectl apply` ordering works).
#
# qwen2.5:0.5b is tiny — fine for verifying the wiring, not much use for
# real conversation. See the README for swapping in something bigger.

OLLAMA_MODEL = "qwen2.5:0.5b"

OllamaData = PersistentVolumeClaim.new(name: "ollama-data", storage: "10Gi")

OllamaManifest = Manifest.new(
  OllamaData,

  DeploymentWithService.new(
    name: "ollama",
    image: "ollama/ollama:latest",
    port: 11434,
    volume_mounts: {
      "/root/.ollama" => OllamaData,
    },
  ),

  Job.new(
    name: "ollama-pull-model",
    image: "ollama/ollama:latest",
    backoff_limit: 10,
    ttl: 600,
    command: ["ollama", "pull", OLLAMA_MODEL],
    env: {
      "OLLAMA_HOST" => "http://ollama:11434",
    },
  ),
)
