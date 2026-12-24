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

"""Regression tests for inference-ref-arch tutorial manifests and overlays."""

from __future__ import annotations

import re
import unittest
from pathlib import Path

_REPO_ROOT = Path(__file__).resolve().parents[8]
_MANIFESTS_ROOT = (
    _REPO_ROOT / "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests"
)
_DOCS_ROOT = _REPO_ROOT / "docs/platforms/gke/base/use-cases/inference-ref-arch"

_VLLM_FAMILIES: tuple[str, ...] = (
    "online-inference-gpu/vllm",
    "online-inference-tpu/vllm",
)

_PINNED_CLOUD_SDK_RE = re.compile(
    r"^\s*image:\s*gcr\.io/google\.com/cloudsdktool/cloud-sdk:"
    r"\d+\.\d+\.\d+-slim\s*$",
    re.MULTILINE,
)
_NAME_SUFFIX_RE = re.compile(r'^nameSuffix:\s*"?([^"\s]+)"?\s*$', re.MULTILINE)
_NEW_NAME_RE = re.compile(r"^\s*newName:\s*(\S+)\s*$", re.MULTILINE)
_CONTAINER_IMAGE_REPLACEMENT_RE = re.compile(
    r"^\s*fieldPath:\s*data\.CONTAINER_IMAGE_URL\s*$", re.MULTILINE
)
_EXPORT_HF_MODEL_RE = re.compile(r'export HF_MODEL_ID="([^"]+)"')


def _parse_env_file(path: Path) -> dict[str, str]:
    """Parses simple KEY=VALUE lines from an env file."""
    entries: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        key, value = stripped.split("=", 1)
        entries[key] = value
    return entries


def _iter_vllm_overlays() -> list[tuple[str, Path]]:
    """Returns all non-base vLLM overlay directories across GPU and TPU."""
    overlays: list[tuple[str, Path]] = []
    for family in _VLLM_FAMILIES:
        family_dir = _MANIFESTS_ROOT / family
        for child in sorted(family_dir.glob("*")):
            if child.is_dir() and child.name != "base":
                overlays.append((family, child))
    return overlays


class TutorialManifestsTest(unittest.TestCase):
    """Validates invariants relied on by the GPU and TPU vLLM tutorials."""

    def test_hf_model_download_job_pins_cloud_sdk_image(self) -> None:
        """Prevents floating cloud-sdk:slim regressions (issue #613)."""
        # Note: newer cloud-sdk:*-slim builds dropped pip3 (issue #613), which
        # install_packages.sh relies on. Before bumping the pinned version,
        # verify that pip3 is still included in the target image.
        job_yaml = _MANIFESTS_ROOT / "model-download/huggingface/job.yaml"
        content = job_yaml.read_text(encoding="utf-8")
        self.assertRegex(
            content,
            _PINNED_CLOUD_SDK_RE,
            "model-download/huggingface/job.yaml must pin cloud-sdk to a "
            "versioned <major>.<minor>.<patch>-slim tag that includes pip3",
        )

    def test_vllm_overlays_match_tutorial_naming_and_casing(self) -> None:
        """Checks nameSuffix, APP_LABEL, MODEL_ID casing, and image overrides."""
        overlays = _iter_vllm_overlays()
        self.assertGreater(len(overlays), 0)

        for family, overlay_dir in overlays:
            name = overlay_dir.name
            label = f"{family}/{name}"
            kustomization = (overlay_dir / "kustomization.yaml").read_text(
                encoding="utf-8"
            )
            env = _parse_env_file(overlay_dir / "runtime.env")

            with self.subTest(overlay=label):
                suffix_match = _NAME_SUFFIX_RE.search(kustomization)
                self.assertIsNotNone(suffix_match, f"Missing nameSuffix in {label}")
                self.assertEqual(suffix_match.group(1), f"-{name}")

                self.assertEqual(env.get("APP_LABEL"), f"vllm-{name}")

                model_id = env.get("MODEL_ID", "")
                self.assertIn("/", model_id)
                self.assertEqual(
                    model_id,
                    model_id.lower(),
                    f"MODEL_ID in {label} must be lowercase to match "
                    "hf-model-to-gcs upload paths",
                )

                new_names = _NEW_NAME_RE.findall(kustomization)
                for new_name in new_names:
                    self.assertIn(
                        "/",
                        new_name,
                        f"Image newName '{new_name}' in {label} must include "
                        "repository org/prefix",
                    )

                if new_names:
                    self.assertNotRegex(
                        kustomization,
                        _CONTAINER_IMAGE_REPLACEMENT_RE,
                        f"Overlay {label} with an images override must not "
                        "overwrite it with data.CONTAINER_IMAGE_URL",
                    )

                if "gemma-4" in name:
                    self.assertGreater(
                        len(new_names),
                        0,
                        f"Gemma 4 overlay {label} must override the vLLM image",
                    )

    def test_vllm_overlay_model_ids_consistent_by_model_name(self) -> None:
        """Ensures the same MODEL_NAME maps to the same MODEL_ID everywhere."""
        seen: dict[str, tuple[str, str]] = {}
        for family, overlay_dir in _iter_vllm_overlays():
            label = f"{family}/{overlay_dir.name}"
            env = _parse_env_file(overlay_dir / "runtime.env")
            model_name = env["MODEL_NAME"]
            model_id = env["MODEL_ID"]
            if model_name in seen:
                prev_label, prev_id = seen[model_name]
                self.assertEqual(
                    model_id,
                    prev_id,
                    f"MODEL_ID mismatch for {model_name}: {label} has "
                    f"'{model_id}' vs {prev_label} '{prev_id}'",
                )
            else:
                seen[model_name] = (label, model_id)

    def test_vllm_docs_export_lowercase_hf_model_id(self) -> None:
        """Ensures tutorial docs use lowercase HF_MODEL_ID matching GCS paths."""
        doc_paths = (
            _DOCS_ROOT / "online-inference-gpu/vllm-with-hf-model.md",
            _DOCS_ROOT / "online-inference-tpu/vllm-with-hf-model.md",
        )
        for doc_path in doc_paths:
            content = doc_path.read_text(encoding="utf-8")
            model_ids = _EXPORT_HF_MODEL_RE.findall(content)
            self.assertGreater(len(model_ids), 0)
            for model_id in model_ids:
                self.assertEqual(
                    model_id,
                    model_id.lower(),
                    f"HF_MODEL_ID '{model_id}' in {doc_path.name} should be "
                    "lowercase to match vLLM /gcs/<MODEL_ID>",
                )


if __name__ == "__main__":
    unittest.main()
