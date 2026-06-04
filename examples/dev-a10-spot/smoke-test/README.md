# SIE AKS Smoke Test

Quick end-to-end test that verifies the SIE cluster can handle inference requests.

## What it tests

1. **encode()** — embeds a sentence using `stella_en_400M_v5`, verifies a dense vector comes back
2. **extract()** — extracts entities (brand, color, etc.) from product text using `gliner_multi-v2.1`
3. **score()** — reranks documents against a query using `bge-reranker-v2-m3`

Each test triggers GPU worker provisioning (if scaled to zero), model loading, and inference.

## Prerequisites

```bash
pip install sie-sdk
```

## Run

```bash
# Port-forward the gateway
kubectl port-forward -n sie svc/sie-gateway 8080:8080 &

# Run the test
python test_sie.py
```

Or if you have an ingress host:

```bash
SIE_CLUSTER_URL=https://sie.example.com python test_sie.py
```

## First run

The first run will be slow (~5-10 minutes) because:
1. GPU nodes need to scale up from zero (AKS provisions the Spot VM)
2. NVIDIA drivers initialize
3. Models download from Hugging Face and load into GPU memory

Subsequent runs reuse warm workers and complete in seconds.

## Environment variables

| Variable | Default | Description |
|---|---|---|
| `SIE_CLUSTER_URL` | `http://localhost:8080` | Gateway URL |
| `SIE_API_KEY` | `""` | API key (if auth enabled) |
| `SIE_GPU` | `""` | GPU pool name (empty = auto) |
| `SIE_TIMEOUT` | `600` | Provisioning timeout in seconds |
