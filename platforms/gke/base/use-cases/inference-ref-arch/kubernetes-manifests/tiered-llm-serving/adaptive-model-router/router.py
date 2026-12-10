# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""OpenAI-compatible Adaptive Model Router fronting GKE Inference Gateway."""

import json
import os
import threading
import urllib.error
import urllib.request
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

GATEWAY_URL = os.environ["INFERENCE_GATEWAY_URL"].rstrip("/")
REASONING_MODEL = os.environ.get("REASONING_MODEL", "deepseek-ai/DeepSeek-V4-Pro")
FAST_MODEL = os.environ.get("FAST_MODEL", "google/gemma-4-31b-it")
GEMINI_DECISIONS_API_URL = os.environ.get("GEMINI_DECISIONS_API_URL", "").strip()
LISTEN_PORT = int(os.environ.get("PORT", "8080"))

REASONING_KEYWORDS = (
    "architect",
    "design",
    "plan",
    "refactor",
    "root cause",
    "security audit",
    "step by step",
)

METRICS_LOCK = threading.Lock()
ROUTED_REQUESTS: Counter[tuple[str, str, str]] = Counter()


def classify_tier(headers: dict[str, str], payload: dict) -> tuple[str, str, str]:
    """Selects (tier, model_id, reason) using headers, optional Gemini API, or rules."""
    explicit_tier = headers.get("x-model-tier", "").strip().lower()
    if explicit_tier in ("frontier", "deep", "reasoning"):
        return ("reasoning", REASONING_MODEL, "header_override")
    if explicit_tier in ("fast", "tool", "triage"):
        return ("fast", FAST_MODEL, "header_override")

    requested_model = str(payload.get("model", "")).strip()
    if requested_model and requested_model.lower() == REASONING_MODEL.lower():
        return ("reasoning", REASONING_MODEL, "explicit_model")
    if requested_model and requested_model.lower() == FAST_MODEL.lower():
        return ("fast", FAST_MODEL, "explicit_model")

    if GEMINI_DECISIONS_API_URL:
        try:
            req = urllib.request.Request(
                GEMINI_DECISIONS_API_URL,
                data=json.dumps({"payload": payload}).encode("utf-8"),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=2) as resp:
                decision = json.loads(resp.read().decode("utf-8"))
                tier = str(decision.get("tier", "fast")).lower()
                if tier in ("frontier", "reasoning"):
                    return ("reasoning", REASONING_MODEL, "gemini_decisions_api")
                return ("fast", FAST_MODEL, "gemini_decisions_api")
        except Exception:
            pass

    if payload.get("tools") or payload.get("tool_choice"):
        return ("fast", FAST_MODEL, "tool_call_rule")

    messages = payload.get("messages", [])
    combined = " ".join(
        str(m.get("content", "")) for m in messages if isinstance(m, dict)
    ).lower()
    if len(combined) > 4000 or any(kw in combined for kw in REASONING_KEYWORDS):
        return ("reasoning", REASONING_MODEL, "complexity_rule")

    return ("fast", FAST_MODEL, "default_fast_rule")


class RouterHandler(BaseHTTPRequestHandler):
    """HTTP handler exposing OpenAI-compatible endpoints, healthz, and metrics."""

    def log_message(self, format: str, *args) -> None:
        return

    def _send_json(self, status: int, body: dict) -> None:
        raw = json.dumps(body).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self) -> None:
        if self.path in ("/", "/healthz", "/health"):
            self._send_json(
                200,
                {
                    "status": "ok",
                    "service": "adaptive-model-router",
                    "tiers": {"reasoning": REASONING_MODEL, "fast": FAST_MODEL},
                },
            )
            return

        if self.path == "/v1/models":
            self._send_json(
                200,
                {
                    "object": "list",
                    "data": [
                        {
                            "id": REASONING_MODEL,
                            "object": "model",
                            "owned_by": "tier-1-reasoning",
                        },
                        {
                            "id": FAST_MODEL,
                            "object": "model",
                            "owned_by": "tier-2-fast",
                        },
                        {
                            "id": "auto",
                            "object": "model",
                            "owned_by": "adaptive-model-router",
                        },
                    ],
                },
            )
            return

        if self.path == "/metrics":
            lines = [
                (
                    "# HELP adaptive_router_requests_total"
                    " Requests routed by tier, model, and rule."
                ),
                "# TYPE adaptive_router_requests_total counter",
            ]
            with METRICS_LOCK:
                for (tier, model, reason), count in sorted(ROUTED_REQUESTS.items()):
                    metric = (
                        "adaptive_router_requests_total"
                        f'{{tier="{tier}",model="{model}",reason="{reason}"}}'
                        f" {count}"
                    )
                    lines.append(metric)
            raw = ("\n".join(lines) + "\n").encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; version=0.0.4")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
            return

        self._send_json(404, {"error": f"Unknown path: {self.path}"})

    def do_POST(self) -> None:
        content_len = int(self.headers.get("Content-Length", "0"))
        body_bytes = self.rfile.read(content_len) if content_len > 0 else b"{}"
        try:
            payload = json.loads(body_bytes.decode("utf-8"))
        except Exception:
            payload = {}

        lower_headers = {k.lower(): v for k, v in self.headers.items()}
        tier, model_id, reason = classify_tier(lower_headers, payload)
        with METRICS_LOCK:
            ROUTED_REQUESTS[(tier, model_id, reason)] += 1

        if isinstance(payload, dict):
            payload["model"] = model_id
            forward_bytes = json.dumps(payload).encode("utf-8")
        else:
            forward_bytes = body_bytes

        upstream_headers = {
            "Content-Type": "application/json",
            "X-Model-Tier": tier,
            "X-Model-Name": model_id,
            "X-Router-Decision-Reason": reason,
        }
        if "x-accelerator-override" in lower_headers:
            upstream_headers["X-Accelerator-Override"] = lower_headers[
                "x-accelerator-override"
            ]

        upstream_req = urllib.request.Request(
            f"{GATEWAY_URL}{self.path}",
            data=forward_bytes,
            headers=upstream_headers,
            method="POST",
        )
        try:
            with urllib.request.urlopen(upstream_req, timeout=300) as resp:
                resp_bytes = resp.read()
                self.send_response(resp.status)
                self.send_header(
                    "Content-Type",
                    resp.headers.get("Content-Type", "application/json"),
                )
                self.send_header("X-Routed-Tier", tier)
                self.send_header("X-Routed-Model", model_id)
                self.send_header("Content-Length", str(len(resp_bytes)))
                self.end_headers()
                self.wfile.write(resp_bytes)
        except urllib.error.HTTPError as exc:
            err_bytes = exc.read()
            self.send_response(exc.code)
            self.send_header("Content-Type", "application/json")
            self.send_header("X-Routed-Tier", tier)
            self.send_header("X-Routed-Model", model_id)
            self.send_header("Content-Length", str(len(err_bytes)))
            self.end_headers()
            self.wfile.write(err_bytes)
        except Exception as exc:
            self._send_json(
                502,
                {
                    "error": "upstream_inference_gateway_unavailable",
                    "routed_tier": tier,
                    "routed_model": model_id,
                    "detail": str(exc),
                },
            )


if __name__ == "__main__":
    server = ThreadingHTTPServer(("0.0.0.0", LISTEN_PORT), RouterHandler)
    server.serve_forever()
