# syntax=docker.io/docker/dockerfile:1.17.1

# Copyright 2025 Google LLC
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

ARG AR_PROJECT_ID
ARG AR_LOCATION

FROM $${AR_LOCATION}-docker.pkg.dev/$${AR_PROJECT_ID}/${cloudbuild_cws_image_registry_upstream_name}/base:latest AS builder

ENV COMFY_VERSION="0.18.5"
ENV CUDA_VERSION="13.0"
ENV PYTORCH_VERSION="2.14.1"
ENV COMFY_DIR="/comfy"
ENV COMFYUI_DIR="$${COMFY_DIR}/ComfyUI"

WORKDIR $${COMFY_DIR}
SHELL ["/bin/bash", "-c"]

RUN --mount=type=cache,target=/root/.cache/pip \
  --mount=type=cache,target=/root/.cache/uv \
  pip install --break-system-packages uv && \
  uv venv && \
  source $${COMFY_DIR}/.venv/bin/activate && \
  uv pip install comfy-cli pip && \
  uv pip install torch==$${PYTORCH_VERSION} torchvision torchaudio --index-url https://download.pytorch.org/whl/cu$${CUDA_VERSION//.} && \
  comfy --skip-prompt --workspace=$${COMFY_DIR} tracking disable && \
  comfy --skip-prompt --workspace=$${COMFYUI_DIR} install --cuda-version=$${CUDA_VERSION} --fast-deps --nvidia --version=$${COMFY_VERSION} && \
  comfy --skip-prompt set-default $${COMFYUI_DIR} && \
  comfy node install ComfyUI-VideoHelperSuite@nightly && \
  comfy node install ComfyUI-Custom-Scripts@nightly

ARG COMFYUI_CUSTOM_NODE_PATH="$${COMFYUI_DIR}/custom_nodes"
COPY --chmod=700 --from=custom_nodes ./google_genmedia $${COMFYUI_CUSTOM_NODE_PATH}/google_genmedia

RUN --mount=type=cache,target=/root/.cache/uv \
  source $${COMFY_DIR}/.venv/bin/activate && \
  uv pip install -r $${COMFYUI_CUSTOM_NODE_PATH}/google_genmedia/requirements.txt

FROM $${AR_LOCATION}-docker.pkg.dev/$${AR_PROJECT_ID}/${cloudbuild_cws_image_registry_upstream_name}/base:latest AS runtime

ENV COMFY_VERSION="0.18.5"
ENV CUDA_VERSION="13.0"
ENV PYTORCH_VERSION="2.14.1"

ARG GID=1000
ARG UID=1000
ARG USER=user

ENV COMFY_DIR="/comfy"
WORKDIR $${COMFY_DIR}

SHELL ["/bin/bash", "-c"]

COPY --chmod=700 --from=my_context ./ /
COPY --link --from=builder $${COMFY_DIR} $${COMFY_DIR}
COPY --link --from=builder /root/.config/comfy-cli /root/.config/comfy-cli

ENV USER_HOME_DIR="/home/$${USER}"
ENV COMFYUI_DIR="$${COMFY_DIR}/ComfyUI"
ENV LD_LIBRARY_PATH="/var/lib/nvidia/lib64"
ENV PATH="/home/$${USER}/.local/bin:$${PATH}:/var/lib/nvidia/bin"

ARG COMFYUI_CUSTOM_NODE_PATH="$${COMFYUI_DIR}/custom_nodes"
ENV INPUT_DIR="$${COMFYUI_DIR}/input"
ENV MODEL_DIR="$${COMFYUI_DIR}/models"
ENV OUTPUT_DIR="$${COMFYUI_DIR}/output"
ENV WORKFLOWS_DIR="$${COMFYUI_DIR}/user/default/workflows"
