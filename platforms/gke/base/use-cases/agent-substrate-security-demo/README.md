# GKE Agent Substrate Security & Detonation Reference Architecture

## Overview

This reference architecture and interactive 4-Act Red Team vs. Blue Team testbed
demonstrates how to build secure runtimes for autonomous AI agents on GKE that
execute untrusted code, call external APIs, and maintain stateful memory.
Extending the GKE Base Platform with Agent Substrate (`v1.0.0`), it combines
in-pod `gVisor` user-space kernel sandboxing (`ateworker-gvisor`), zero-secret
egress boundaries with mTLS/SPIFFE wire-level credential injection
(`atenet-router` and `atenet-egress`), and sub-second Cloud Storage memory
snapshot recovery, paired with Google Agent Development Kit (`google-adk`) and
Gemini models on Vertex AI. The repository includes standalone script deployment
(`Option A`), GKE Base Platform Terraservices (`Option B`), and canned PromQL
and Cloud Logging queries for defense-in-depth agent isolation.

- Architecture & production best practices:
  [Secure Runtimes for AI Agents on GKE: Agent Substrate Security & Detonation Reference Architecture](/docs/platforms/gke/base/use-cases/agent-substrate-security-demo/README.md)
- Deployment & verification guide (`Option A` standalone scripts and `Option B`
  GKE Base Platform Terraservices):
  [Agent Substrate Security & Detonation Reference Implementation](/platforms/gke/base/use-cases/agent-substrate-security-demo/terraform/README.md)
- Telemetry & forensic log queries:
  [Canned PromQL & Cloud Logging Queries](/platforms/gke/base/use-cases/agent-substrate-security-demo/observability/queries.md)
