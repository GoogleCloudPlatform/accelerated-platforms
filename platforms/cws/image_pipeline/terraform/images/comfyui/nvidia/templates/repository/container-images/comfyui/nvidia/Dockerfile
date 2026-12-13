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

ENV COMFY_DIR="/comfy"
ENV COMFYUI_DIR_NAME="ComfyUI"
ENV COMFYUI_DIR="$${COMFY_DIR}/$${COMFYUI_DIR_NAME}"
ENV COMFY_VERSION="0.18.5"
ENV CUDA_VERSION="13.0"
ENV PYTORCH_VERSION="2.14.1"
ENV DEBIAN_FRONTEND="noninteractive"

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
  comfy node install comfyui-browser && \
  comfy node install ComfyUI-Custom-Scripts@nightly && \
  comfy node install ComfyUI-VideoHelperSuite@nightly && \
  comfy node install https://github.com/GoogleCloudPlatform/comfyui-google-genmedia-custom-nodes

FROM $${AR_LOCATION}-docker.pkg.dev/$${AR_PROJECT_ID}/${cloudbuild_cws_image_registry_upstream_name}/base:latest AS runtime

ENV COMFY_DIR="/comfy"
WORKDIR $${COMFY_DIR}

ENV DEBIAN_FRONTEND="noninteractive"

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
  --mount=type=cache,target=/var/lib/apt,sharing=locked \
  rm -f /etc/apt/apt.conf.d/docker-clean && \
  wget -qO - https://packages.cloud.google.com/apt/doc/apt-key.gpg | gpg --dearmor -o /usr/share/keyrings/packages.cloud.google.com_apt-key.gpg && \
  echo "deb [signed-by=/usr/share/keyrings/packages.cloud.google.com_apt-key.gpg] https://packages.cloud.google.com/apt gcsfuse-$(lsb_release -c -s) main" > /etc/apt/sources.list.d/gcsfuse.list && \
  apt-get update && \
  apt-get upgrade -y && \
  apt-get install -y --no-install-recommends gcsfuse

ARG GID=1000
ARG UID=1000
ARG USER=user

SHELL ["/bin/bash", "-c"]

ENV COMFY_VERSION="0.18.5"
ENV CUDA_VERSION="13.0"
ENV PYTORCH_VERSION="2.14.1"

COPY --link --from=builder $${COMFY_DIR} $${COMFY_DIR}
COPY --link --from=builder /root/.config/comfy-cli /root/.config/comfy-cli
COPY --chmod=755 --from=my_context ./etc/workstation-startup.d/110_start-comfyui.sh /etc/workstation-startup.d/110_start-comfyui.sh

ENV COMFYUI_DIR_NAME="ComfyUI"
ENV LD_LIBRARY_PATH="/var/lib/nvidia/lib64"
ENV USER_HOME_DIR="/home/$${USER}"

ENV COMFYUI_DIR="$${COMFY_DIR}/$${COMFYUI_DIR_NAME}"
ENV PATH="$${USER_HOME_DIR}/.local/bin:$${PATH}:/var/lib/nvidia/bin"
ENV USER_COMFYUI_DIR="$${USER_HOME_DIR}/$${COMFYUI_DIR_NAME}"

ARG COMFYUI_CUSTOM_NODE_DIR="custom_nodes"
ENV COMFYUI_INPUT_DIR="input"
ENV COMFYUI_MODELS_DIR="models"
ENV COMFYUI_OUTPUT_DIR="output"
ENV COMFYUI_WORKFLOWS_DIR="user/default/workflows"
