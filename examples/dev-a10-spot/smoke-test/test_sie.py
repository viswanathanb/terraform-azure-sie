#!/usr/bin/env python3
"""SIE AKS smoke test — verify the cluster can encode, extract, and rerank.

Runs three inference calls against the SIE gateway to confirm GPU workers
are responsive and the full request path works end-to-end.

Prerequisites:
  pip install sie-sdk

Usage:
  # Port-forward the gateway (if no ingress host configured):
  kubectl port-forward -n sie svc/sie-gateway 8080:8080 &

  # Run the smoke test:
  python test_sie.py

  # Or point at an ingress host:
  SIE_CLUSTER_URL=https://sie.example.com python test_sie.py
"""

import os
import sys
import time

from sie_sdk import SIEClient
from sie_sdk.types import Item


CLUSTER_URL = os.environ.get("SIE_CLUSTER_URL", "http://localhost:8080")
API_KEY = os.environ.get("SIE_API_KEY", "")
GPU = os.environ.get("SIE_GPU", "cpu")
TIMEOUT = int(os.environ.get("SIE_TIMEOUT", "600"))

EMBEDDING_MODEL = "NovaSearch/stella_en_400M_v5"
RERANKER_MODEL = "BAAI/bge-reranker-v2-m3"
EXTRACTOR_MODEL = "urchade/gliner_multi-v2.1"


def test_encode(client):
    """Encode a sentence and verify we get a dense vector back."""
    print("1. Testing encode()...")
    start = time.time()
    result = client.encode(
        EMBEDDING_MODEL,
        Item(text="Azure Kubernetes Service with GPU inference"),
        gpu=GPU,
        wait_for_capacity=True,
        provision_timeout_s=TIMEOUT,
    )
    elapsed = time.time() - start
    assert "dense" in result, f"Expected 'dense' key in result, got: {list(result.keys())}"
    dim = len(result["dense"])
    print(f"   PASS — {dim}d vector in {elapsed:.1f}s")
    return True


def test_extract(client):
    """Extract entities from product text."""
    print("2. Testing extract()...")
    start = time.time()
    results = client.extract(
        EXTRACTOR_MODEL,
        [Item(id="p1", text="Apple MacBook Pro 16-inch with M3 Max chip, 64GB RAM, Space Black")],
        labels=["brand", "product_type", "color", "size"],
        gpu=GPU,
        wait_for_capacity=True,
        provision_timeout_s=TIMEOUT,
    )
    elapsed = time.time() - start
    assert len(results) > 0, "Expected at least one result"
    entities = results[0].get("entities", [])
    labels_found = [e["label"] for e in entities]
    print(f"   PASS — extracted {len(entities)} entities ({', '.join(labels_found)}) in {elapsed:.1f}s")
    return True


def test_rerank(client):
    """Rerank documents against a query using cross-encoder."""
    print("3. Testing score() (reranking)...")
    query = Item(text="best laptop for machine learning")
    docs = [
        Item(id="d1", text="MacBook Pro M3 Max with 64GB unified memory for AI workloads"),
        Item(id="d2", text="Cotton t-shirt in navy blue, size medium, machine washable"),
        Item(id="d3", text="NVIDIA RTX 4090 GPU with 24GB VRAM for deep learning training"),
    ]
    start = time.time()
    result = client.score(
        RERANKER_MODEL,
        query,
        docs,
        gpu=GPU,
        wait_for_capacity=True,
        provision_timeout_s=TIMEOUT,
    )
    elapsed = time.time() - start
    scores = result.get("scores", [])
    assert len(scores) == 3, f"Expected 3 scores, got {len(scores)}"
    scores.sort(key=lambda s: s["rank"])
    print(f"   PASS — ranked {len(scores)} docs in {elapsed:.1f}s")
    for s in scores:
        print(f"         #{s['rank']} {s['item_id']}: {s['score']:.4f}")
    return True


def main():
    print(f"SIE AKS Smoke Test")
    print(f"  Cluster: {CLUSTER_URL}")
    print(f"  GPU:     {GPU or '(auto)'}")
    print()

    passed = 0
    failed = 0

    with SIEClient(CLUSTER_URL, api_key=API_KEY) as client:
        for test_fn in [test_encode, test_extract, test_rerank]:
            try:
                test_fn(client)
                passed += 1
            except Exception as e:
                print(f"   FAIL — {e}")
                failed += 1
            print()

    print(f"Results: {passed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
