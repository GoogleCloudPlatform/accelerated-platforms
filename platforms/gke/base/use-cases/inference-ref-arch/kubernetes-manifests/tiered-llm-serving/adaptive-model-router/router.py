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

import http.client
import io
import json
import os
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

GATEWAY_URL = os.environ.get("INFERENCE_GATEWAY_URL", "http://127.0.0.1:80").rstrip("/")
GATEWAY_URLS_RAW = os.environ.get("INFERENCE_GATEWAY_URLS", "").strip()
REASONING_MODEL = os.environ.get("REASONING_MODEL", "deepseek-ai/DeepSeek-V4-Pro")


def parse_gateway_urls(raw: str, fallback_url: str) -> list[tuple[str, str]]:
    """Parses comma-separated 'region=url' entries or falls back to single gateway."""
    entries: list[tuple[str, str]] = []
    if raw:
        for idx, item in enumerate(raw.split(",")):
            item = item.strip()
            if not item:
                continue
            if "=" in item:
                region, url = item.split("=", 1)
                entries.append((region.strip(), url.strip().rstrip("/")))
            else:
                entries.append((f"region-{idx}", item.rstrip("/")))
    if not entries:
        entries.append(("primary", fallback_url.rstrip("/")))
    return entries


GATEWAYS: list[tuple[str, str]] = parse_gateway_urls(GATEWAY_URLS_RAW, GATEWAY_URL)
FAST_MODEL = os.environ.get("FAST_MODEL", "google/gemma-4-31b-it")
GEMINI_DECISIONS_API_URL = os.environ.get("GEMINI_DECISIONS_API_URL", "").strip()
LISTEN_PORT = int(os.environ.get("PORT", "8080"))
UPSTREAM_TIMEOUT_SECONDS = int(os.environ.get("UPSTREAM_TIMEOUT_SECONDS", "3600"))
UPSTREAM_CONNECT_TIMEOUT_SECONDS = float(
    os.environ.get("UPSTREAM_CONNECT_TIMEOUT_SECONDS", "5")
)
CB_FAILURE_THRESHOLD = int(os.environ.get("CB_FAILURE_THRESHOLD", "3"))
CB_COOLDOWN_SECONDS = float(os.environ.get("CB_COOLDOWN_SECONDS", "30"))
STREAM_CHUNK_SIZE = 8192
RETRYABLE_STATUS_CODES = frozenset({502, 503, 504})

REASONING_KEYWORDS = (
    "architect",
    "design",
    "plan",
    "refactor",
    "root cause",
    "security audit",
    "step by step",
)


class TierCircuitBreaker:
    """Per-tier circuit breaker that trips to GPU after consecutive TPU failures."""

    def __init__(
        self,
        failure_threshold: int = CB_FAILURE_THRESHOLD,
        cooldown_seconds: float = CB_COOLDOWN_SECONDS,
        clock=time.monotonic,
    ) -> None:
        self.failure_threshold = failure_threshold
        self.cooldown_seconds = cooldown_seconds
        self._clock = clock
        self._lock = threading.Lock()
        self._failures: dict[str, int] = {}
        self._open_until: dict[str, float] = {}

    def is_open(self, tier: str) -> bool:
        with self._lock:
            return self._clock() < self._open_until.get(tier, 0.0)

    def record_success(self, tier: str) -> None:
        with self._lock:
            self._failures[tier] = 0
            self._open_until[tier] = 0.0

    def record_failure(self, tier: str) -> bool:
        with self._lock:
            failures = self._failures.get(tier, 0) + 1
            self._failures[tier] = failures
            if failures >= self.failure_threshold:
                self._open_until[tier] = self._clock() + self.cooldown_seconds
                return True
            return False

    def snapshot(self) -> dict[str, int]:
        now = self._clock()
        with self._lock:
            tiers = set(self._failures.keys()) | set(self._open_until.keys())
            tiers |= {"reasoning", "fast"}
            return {
                t: 1 if now < self._open_until.get(t, 0.0) else 0 for t in sorted(tiers)
            }

    def reset(self) -> None:
        with self._lock:
            self._failures.clear()
            self._open_until.clear()


METRICS_LOCK = threading.Lock()
ROUTED_REQUESTS: Counter[tuple[str, str, str, str]] = Counter()
FALLBACK_REQUESTS: Counter[tuple[str, str, str]] = Counter()
CIRCUIT_BREAKER = TierCircuitBreaker()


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


DIRECT_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def _open_upstream(
    gateway_url: str, path: str, body: bytes, headers: dict[str, str], timeout: int
) -> http.client.HTTPResponse:
    parsed = urllib.parse.urlsplit(gateway_url)
    host = parsed.hostname or "127.0.0.1"
    port = parsed.port or (443 if parsed.scheme == "https" else 80)
    conn_cls = (
        http.client.HTTPSConnection
        if parsed.scheme == "https"
        else http.client.HTTPConnection
    )
    conn = conn_cls(host, port, timeout=UPSTREAM_CONNECT_TIMEOUT_SECONDS)
    try:
        conn.connect()
        if conn.sock is not None:
            conn.sock.settimeout(timeout)
        conn.request("POST", path, body=body, headers=headers)
        resp = conn.getresponse()
        if resp.status >= 400:
            err_body = resp.read()
            err_hdrs = resp.headers
            status = resp.status
            reason = resp.reason
            conn.close()
            raise urllib.error.HTTPError(
                f"{gateway_url}{path}",
                status,
                reason,
                err_hdrs,
                io.BytesIO(err_body),
            )
        return resp
    except Exception:
        conn.close()
        raise


class RouterHandler(BaseHTTPRequestHandler):
    """HTTP handler exposing OpenAI-compatible endpoints, healthz, and metrics."""

    protocol_version = "HTTP/1.1"

    def log_message(self, format: str, *args) -> None:
        return

    def _send_json(
        self, status: int, body: dict, extra_headers: dict[str, str] | None = None
    ) -> None:
        raw = json.dumps(body).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        if extra_headers:
            for key, value in extra_headers.items():
                self.send_header(key, value)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)
        self.wfile.flush()

    def _stream_response(
        self,
        resp: http.client.HTTPResponse,
        tier: str,
        model_id: str,
        accelerator: str,
        region: str,
        fallback_used: bool,
    ) -> None:
        content_type = resp.headers.get("Content-Type", "application/json")
        content_length = resp.headers.get("Content-Length")
        use_chunked = content_length is None

        self.send_response(resp.status)
        self.send_header("Content-Type", content_type)
        self.send_header("X-Routed-Tier", tier)
        self.send_header("X-Routed-Model", model_id)
        self.send_header("X-Served-Accelerator", accelerator)
        self.send_header("X-Served-Region", region)
        self.send_header("X-Fallback-Used", "true" if fallback_used else "false")
        if use_chunked:
            self.send_header("Transfer-Encoding", "chunked")
            self.send_header("Cache-Control", "no-cache")
        else:
            self.send_header("Content-Length", content_length)
        self.end_headers()

        while True:
            chunk = (
                resp.read1(STREAM_CHUNK_SIZE)
                if hasattr(resp, "read1")
                else resp.read(STREAM_CHUNK_SIZE)
            )
            if not chunk:
                break
            if use_chunked:
                self.wfile.write(f"{len(chunk):x}\r\n".encode("ascii"))
                self.wfile.write(chunk)
                self.wfile.write(b"\r\n")
            else:
                self.wfile.write(chunk)
            self.wfile.flush()

        if use_chunked:
            self.wfile.write(b"0\r\n\r\n")
            self.wfile.flush()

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
                            "owned_by": "reasoning-model",
                        },
                        {
                            "id": FAST_MODEL,
                            "object": "model",
                            "owned_by": "fast-model",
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
                    " Requests routed by tier, model, rule, and accelerator."
                ),
                "# TYPE adaptive_router_requests_total counter",
            ]
            with METRICS_LOCK:
                for (tier, model, reason, accel), count in sorted(
                    ROUTED_REQUESTS.items()
                ):
                    metric = (
                        "adaptive_router_requests_total"
                        f'{{tier="{tier}",model="{model}",'
                        f'reason="{reason}",accelerator="{accel}"}}'
                        f" {count}"
                    )
                    lines.append(metric)

                lines.append(
                    "# HELP adaptive_router_fallbacks_total"
                    " Requests that fell back from TPU to GPU."
                )
                lines.append("# TYPE adaptive_router_fallbacks_total counter")
                for (tier, model, fb_reason), count in sorted(
                    FALLBACK_REQUESTS.items()
                ):
                    metric = (
                        "adaptive_router_fallbacks_total"
                        f'{{tier="{tier}",model="{model}",reason="{fb_reason}"}}'
                        f" {count}"
                    )
                    lines.append(metric)

            lines.append(
                "# HELP adaptive_router_circuit_breaker_open"
                " Whether the per-tier TPU circuit breaker is open (1) or closed (0)."
            )
            lines.append("# TYPE adaptive_router_circuit_breaker_open gauge")
            for tier, state in CIRCUIT_BREAKER.snapshot().items():
                lines.append(
                    f'adaptive_router_circuit_breaker_open{{tier="{tier}"}} {state}'
                )

            raw = ("\n".join(lines) + "\n").encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; version=0.0.4")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
            self.wfile.flush()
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

        if isinstance(payload, dict):
            payload["model"] = model_id
            forward_bytes = json.dumps(payload).encode("utf-8")
        else:
            forward_bytes = body_bytes

        base_headers = {
            "Content-Type": "application/json",
            "X-Model-Tier": tier,
            "X-Model-Id": model_id,
            "X-Router-Decision-Reason": reason,
        }

        explicit_accel = lower_headers.get("x-accelerator-override", "").strip().lower()
        gateways = (
            GATEWAYS
            if GATEWAY_URLS_RAW or len(GATEWAYS) > 1
            else [("primary", GATEWAY_URL)]
        )
        primary_region = gateways[0][0]

        if explicit_accel == "gpu":
            candidates = [(r, u, "gpu") for r, u in gateways]
        else:
            candidates = [(r, u, "tpu") for r, u in gateways] + [
                (r, u, "gpu") for r, u in gateways
            ]

        resp = None
        last_http_error: urllib.error.HTTPError | None = None
        last_exc: Exception | None = None
        served_region = primary_region
        served_accel = candidates[0][2]
        fallback_used = False
        skipped_open = False

        for idx, (region, gw_url, accel) in enumerate(candidates):
            cb_key = f"{region}:{tier}:{accel}" if len(gateways) > 1 else tier
            if accel == "tpu" or len(gateways) > 1:
                if CIRCUIT_BREAKER.is_open(cb_key):
                    skipped_open = True
                    continue

            attempt_headers = dict(base_headers)
            if accel == "gpu":
                attempt_headers["X-Accelerator-Override"] = "gpu"

            is_fallback = (explicit_accel != "gpu" and accel == "gpu") or (
                region != primary_region
            )
            if is_fallback and skipped_open and not fallback_used:
                with METRICS_LOCK:
                    FALLBACK_REQUESTS[(tier, model_id, "circuit_open")] += 1

            served_region = region
            served_accel = accel
            fallback_used = is_fallback

            try:
                resp = _open_upstream(
                    gw_url,
                    self.path,
                    forward_bytes,
                    attempt_headers,
                    UPSTREAM_TIMEOUT_SECONDS,
                )
                if accel == "tpu" or len(gateways) > 1:
                    CIRCUIT_BREAKER.record_success(cb_key)
                break
            except urllib.error.HTTPError as exc:
                has_more = idx < len(candidates) - 1
                if exc.code in RETRYABLE_STATUS_CODES and has_more:
                    exc.close()
                    if accel == "tpu" or len(gateways) > 1:
                        CIRCUIT_BREAKER.record_failure(cb_key)
                    with METRICS_LOCK:
                        FALLBACK_REQUESTS[(tier, model_id, "upstream_error")] += 1
                    continue
                last_http_error = exc
                break
            except (
                urllib.error.URLError,
                OSError,
                TimeoutError,
                http.client.HTTPException,
            ) as exc:
                has_more = idx < len(candidates) - 1
                if has_more:
                    if accel == "tpu" or len(gateways) > 1:
                        CIRCUIT_BREAKER.record_failure(cb_key)
                    with METRICS_LOCK:
                        FALLBACK_REQUESTS[(tier, model_id, "upstream_error")] += 1
                    continue
                last_exc = exc
                break

        with METRICS_LOCK:
            ROUTED_REQUESTS[(tier, model_id, reason, served_accel)] += 1

        if resp is not None:
            try:
                self._stream_response(
                    resp, tier, model_id, served_accel, served_region, fallback_used
                )
            finally:
                resp.close()
            return

        if last_http_error is not None:
            try:
                err_bytes = last_http_error.read()
                self.send_response(last_http_error.code)
                self.send_header("Content-Type", "application/json")
                self.send_header("X-Routed-Tier", tier)
                self.send_header("X-Routed-Model", model_id)
                self.send_header("X-Served-Accelerator", served_accel)
                self.send_header("X-Served-Region", served_region)
                self.send_header(
                    "X-Fallback-Used", "true" if fallback_used else "false"
                )
                self.send_header("Content-Length", str(len(err_bytes)))
                self.end_headers()
                self.wfile.write(err_bytes)
                self.wfile.flush()
            finally:
                last_http_error.close()
            return

        self._send_json(
            502,
            {
                "error": "upstream_inference_gateway_unavailable",
                "routed_tier": tier,
                "routed_model": model_id,
                "served_accelerator": served_accel,
                "served_region": served_region,
                "fallback_used": fallback_used,
                "detail": str(last_exc),
            },
            extra_headers={
                "X-Routed-Tier": tier,
                "X-Routed-Model": model_id,
                "X-Served-Accelerator": served_accel,
                "X-Served-Region": served_region,
                "X-Fallback-Used": "true" if fallback_used else "false",
            },
        )


if __name__ == "__main__":
    server = ThreadingHTTPServer(("0.0.0.0", LISTEN_PORT), RouterHandler)
    server.serve_forever()
