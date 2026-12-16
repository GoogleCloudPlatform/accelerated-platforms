# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Unit tests for adaptive-model-router (tiering, failover, breaker, streaming)."""

import http.client
import importlib.util
import json
import threading
import unittest
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[8]
ROUTER_PATH = (
    REPO_ROOT / "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/"
    "tiered-llm-serving/adaptive-model-router/router.py"
)


def _load_router_module():
    spec = importlib.util.spec_from_file_location("adaptive_router", ROUTER_PATH)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


class _FakeClock:
    def __init__(self, start: float = 100.0) -> None:
        self.now = start

    def __call__(self) -> float:
        return self.now

    def advance(self, seconds: float) -> None:
        self.now += seconds


class TestAdaptiveModelRouter(unittest.TestCase):
    """Exercises router.py over live loopback HTTP against a controllable upstream."""

    def setUp(self) -> None:
        self.router = _load_router_module()
        self.clock = _FakeClock()
        self.router.CIRCUIT_BREAKER = self.router.TierCircuitBreaker(
            failure_threshold=3,
            cooldown_seconds=30.0,
            clock=self.clock,
        )
        self.router.ROUTED_REQUESTS.clear()
        self.router.FALLBACK_REQUESTS.clear()

        self.received_requests: list[dict] = []
        self.tpu_status = 200
        self.gpu_status = 200
        self.stream_release = threading.Event()
        self.first_chunk_sent = threading.Event()

        test_case = self

        class UpstreamHandler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, format: str, *args) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                body = self.rfile.read(length) if length > 0 else b"{}"
                headers_lower = {k.lower(): v for k, v in self.headers.items()}
                test_case.received_requests.append(
                    {
                        "path": self.path,
                        "headers": headers_lower,
                        "payload": json.loads(body.decode("utf-8")),
                    }
                )
                is_gpu = headers_lower.get("x-accelerator-override") == "gpu"
                status = test_case.gpu_status if is_gpu else test_case.tpu_status

                if status != 200:
                    err = json.dumps({"error": f"status_{status}"}).encode("utf-8")
                    self.send_response(status)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Content-Length", str(len(err)))
                    self.end_headers()
                    self.wfile.write(err)
                    self.wfile.flush()
                    return

                payload = json.loads(body.decode("utf-8"))
                if payload.get("stream"):
                    self.send_response(200)
                    self.send_header("Content-Type", "text/event-stream")
                    self.send_header("Transfer-Encoding", "chunked")
                    self.end_headers()
                    chunk1 = b'data: {"choices":[{"delta":{"content":"hello"}}]}\n\n'
                    self.wfile.write(f"{len(chunk1):x}\r\n".encode("ascii"))
                    self.wfile.write(chunk1)
                    self.wfile.write(b"\r\n")
                    self.wfile.flush()
                    test_case.first_chunk_sent.set()
                    test_case.stream_release.wait(timeout=5)
                    chunk2 = (
                        b'data: {"choices":[{"delta":{"content":" world"}}]}\n\n'
                        b"data: [DONE]\n\n"
                    )
                    self.wfile.write(f"{len(chunk2):x}\r\n".encode("ascii"))
                    self.wfile.write(chunk2)
                    self.wfile.write(b"\r\n0\r\n\r\n")
                    self.wfile.flush()
                    return

                resp = json.dumps(
                    {
                        "id": "completion-test",
                        "accelerator": "gpu" if is_gpu else "tpu",
                        "model": payload.get("model"),
                    }
                ).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(resp)))
                self.end_headers()
                self.wfile.write(resp)
                self.wfile.flush()

        self.upstream = ThreadingHTTPServer(("127.0.0.1", 0), UpstreamHandler)
        self.upstream_thread = threading.Thread(
            target=self.upstream.serve_forever, daemon=True
        )
        self.upstream_thread.start()

        self.router.GATEWAY_URL = f"http://127.0.0.1:{self.upstream.server_port}"
        self.router_server = ThreadingHTTPServer(
            ("127.0.0.1", 0), self.router.RouterHandler
        )
        self.router_thread = threading.Thread(
            target=self.router_server.serve_forever, daemon=True
        )
        self.router_thread.start()
        self.base_url = f"http://127.0.0.1:{self.router_server.server_port}"

    def tearDown(self) -> None:
        self.stream_release.set()
        self.router_server.shutdown()
        self.router_server.server_close()
        self.upstream.shutdown()
        self.upstream.server_close()

    def _post(
        self, path: str, payload: dict, headers: dict[str, str] | None = None
    ) -> tuple[int, dict[str, str], dict]:
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        req_headers = {"Content-Type": "application/json"}
        if headers:
            req_headers.update(headers)
        req = urllib.request.Request(
            f"{self.base_url}{path}",
            data=json.dumps(payload).encode("utf-8"),
            headers=req_headers,
            method="POST",
        )
        try:
            with opener.open(req, timeout=5) as resp:
                return (
                    resp.status,
                    {k.lower(): v for k, v in resp.headers.items()},
                    json.loads(resp.read().decode("utf-8")),
                )
        except urllib.error.HTTPError as exc:
            body = json.loads(exc.read().decode("utf-8"))
            hdrs = {k.lower(): v for k, v in exc.headers.items()}
            exc.close()
            return exc.code, hdrs, body

    def test_tier_classification_and_x_model_id_header(self) -> None:
        status, hdrs, body = self._post(
            "/v1/chat/completions",
            {"model": "auto", "messages": [{"role": "user", "content": "hi"}]},
        )
        self.assertEqual(status, 200)
        self.assertEqual(hdrs["x-routed-tier"], "fast")
        self.assertEqual(hdrs["x-served-accelerator"], "tpu")
        self.assertEqual(hdrs["x-fallback-used"], "false")
        self.assertEqual(body["accelerator"], "tpu")

        sent_headers = self.received_requests[-1]["headers"]
        self.assertEqual(sent_headers["x-model-id"], self.router.FAST_MODEL)
        self.assertNotIn("x-model-name", sent_headers)

        # Complexity keyword triggers reasoning tier
        status, hdrs, _ = self._post(
            "/v1/chat/completions",
            {
                "model": "auto",
                "messages": [
                    {
                        "role": "user",
                        "content": "Please architect a multi-region system",
                    }
                ],
            },
        )
        self.assertEqual(status, 200)
        self.assertEqual(hdrs["x-routed-tier"], "reasoning")
        self.assertEqual(
            self.received_requests[-1]["headers"]["x-model-id"],
            self.router.REASONING_MODEL,
        )

    def test_retry_on_gpu_after_retryable_tpu_errors_and_no_retry_on_400(self) -> None:
        for code in (502, 503, 504):
            self.received_requests.clear()
            self.router.CIRCUIT_BREAKER.reset()
            self.tpu_status = code
            self.gpu_status = 200

            status, hdrs, body = self._post(
                "/v1/completions",
                {"model": "auto", "prompt": "hello"},
                headers={"X-Model-Tier": "fast"},
            )
            self.assertEqual(status, 200)
            self.assertEqual(len(self.received_requests), 2)
            self.assertNotIn(
                "x-accelerator-override", self.received_requests[0]["headers"]
            )
            self.assertEqual(
                self.received_requests[1]["headers"]["x-accelerator-override"], "gpu"
            )
            self.assertEqual(hdrs["x-served-accelerator"], "gpu")
            self.assertEqual(hdrs["x-fallback-used"], "true")
            self.assertEqual(body["accelerator"], "gpu")

        # 400 Bad Request must NOT retry on GPU
        self.received_requests.clear()
        self.router.CIRCUIT_BREAKER.reset()
        self.tpu_status = 400
        status, hdrs, _ = self._post(
            "/v1/chat/completions",
            {"model": "auto", "messages": [{"role": "user", "content": "bad"}]},
        )
        self.assertEqual(status, 400)
        self.assertEqual(len(self.received_requests), 1)
        self.assertEqual(hdrs["x-served-accelerator"], "tpu")
        self.assertEqual(hdrs["x-fallback-used"], "false")

    def test_per_tier_circuit_breaker_and_cooldown_probe(self) -> None:
        self.tpu_status = 503
        self.gpu_status = 200

        # First 3 failures hit TPU then retry GPU, tripping the fast breaker
        for _ in range(3):
            status, hdrs, _ = self._post(
                "/v1/chat/completions",
                {"model": "auto", "messages": [{"role": "user", "content": "ping"}]},
                headers={"X-Model-Tier": "fast"},
            )
            self.assertEqual(status, 200)
            self.assertEqual(hdrs["x-served-accelerator"], "gpu")

        # 4th fast request goes straight to GPU (only 1 upstream call!)
        self.received_requests.clear()
        status, hdrs, _ = self._post(
            "/v1/chat/completions",
            {"model": "auto", "messages": [{"role": "user", "content": "ping"}]},
            headers={"X-Model-Tier": "fast"},
        )
        self.assertEqual(status, 200)
        self.assertEqual(len(self.received_requests), 1)
        self.assertEqual(
            self.received_requests[0]["headers"]["x-accelerator-override"], "gpu"
        )
        self.assertEqual(hdrs["x-served-accelerator"], "gpu")
        self.assertEqual(hdrs["x-fallback-used"], "true")

        # Reasoning tier breaker is independent and still probes TPU first
        self.received_requests.clear()
        self.tpu_status = 200
        status, hdrs, _ = self._post(
            "/v1/chat/completions",
            {"model": "auto", "messages": [{"role": "user", "content": "plan"}]},
            headers={"X-Model-Tier": "reasoning"},
        )
        self.assertEqual(status, 200)
        self.assertEqual(hdrs["x-served-accelerator"], "tpu")

        # Advance clock past cooldown: fast tier probes TPU again and closes breaker
        self.clock.advance(31.0)
        self.received_requests.clear()
        status, hdrs, _ = self._post(
            "/v1/chat/completions",
            {"model": "auto", "messages": [{"role": "user", "content": "ping"}]},
            headers={"X-Model-Tier": "fast"},
        )
        self.assertEqual(status, 200)
        self.assertEqual(len(self.received_requests), 1)
        self.assertEqual(hdrs["x-served-accelerator"], "tpu")
        self.assertEqual(hdrs["x-fallback-used"], "false")

        # Verify /metrics exposes fallback counters and circuit breaker gauge
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with opener.open(f"{self.base_url}/metrics", timeout=5) as resp:
            metrics = resp.read().decode("utf-8")
        self.assertIn("adaptive_router_fallbacks_total", metrics)
        self.assertIn('reason="upstream_error"', metrics)
        self.assertIn('reason="circuit_open"', metrics)
        self.assertIn('accelerator="gpu"', metrics)
        self.assertIn('accelerator="tpu"', metrics)
        self.assertIn("adaptive_router_circuit_breaker_open", metrics)

    def test_streaming_passes_chunks_incrementally_without_buffering(self) -> None:
        conn = http.client.HTTPConnection(
            "127.0.0.1", self.router_server.server_port, timeout=5
        )
        body = json.dumps(
            {
                "model": "auto",
                "stream": True,
                "messages": [{"role": "user", "content": "stream please"}],
            }
        ).encode("utf-8")
        conn.request(
            "POST",
            "/v1/chat/completions",
            body=body,
            headers={"Content-Type": "application/json"},
        )
        resp = conn.getresponse()
        self.assertEqual(resp.status, 200)
        self.assertEqual(resp.getheader("Content-Type"), "text/event-stream")
        self.assertEqual(resp.getheader("X-Served-Accelerator"), "tpu")

        # Read first chunk BEFORE releasing the upstream's second chunk!
        first_bytes = resp.read1(1024)
        self.assertIn(b"hello", first_bytes)
        self.assertNotIn(b"world", first_bytes)

        self.stream_release.set()
        remaining = resp.read()
        self.assertIn(b"world", remaining)
        self.assertIn(b"[DONE]", remaining)
        conn.close()

    def test_multi_region_failover_routes_to_healthy_region(self) -> None:
        # Spin up a second upstream representing europe-west4 where TPU is healthy
        eu_requests: list[dict] = []

        class EuHandler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, format: str, *args) -> None:
                return

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                body = self.rfile.read(length) if length > 0 else b"{}"
                headers_lower = {k.lower(): v for k, v in self.headers.items()}
                eu_requests.append({"headers": headers_lower})
                resp = json.dumps(
                    {
                        "id": "cmpl-eu",
                        "region": "europe-west4",
                        "model": json.loads(body.decode("utf-8")).get("model"),
                    }
                ).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(resp)))
                self.end_headers()
                self.wfile.write(resp)
                self.wfile.flush()

        eu_server = ThreadingHTTPServer(("127.0.0.1", 0), EuHandler)
        eu_thread = threading.Thread(target=eu_server.serve_forever, daemon=True)
        eu_thread.start()
        try:
            self.tpu_status = 503
            self.gpu_status = 503
            self.router.GATEWAYS = [
                ("us-central1", f"http://127.0.0.1:{self.upstream.server_port}"),
                ("europe-west4", f"http://127.0.0.1:{eu_server.server_port}"),
            ]
            status, hdrs, body = self._post(
                "/v1/chat/completions",
                {"model": "auto", "messages": [{"role": "user", "content": "plan"}]},
                headers={"X-Model-Tier": "reasoning"},
            )
            self.assertEqual(status, 200)
            self.assertEqual(hdrs["x-served-region"], "europe-west4")
            self.assertEqual(hdrs["x-served-accelerator"], "tpu")
            self.assertEqual(hdrs["x-fallback-used"], "true")
            self.assertEqual(body["region"], "europe-west4")
            self.assertEqual(len(eu_requests), 1)
        finally:
            self.router.GATEWAYS = [
                ("primary", f"http://127.0.0.1:{self.upstream.server_port}")
            ]
            eu_server.shutdown()
            eu_server.server_close()


if __name__ == "__main__":
    unittest.main()
