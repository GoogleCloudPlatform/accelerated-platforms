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

FROM hashicorp/terraform:1.14.8 AS terraform
FROM koalaman/shellcheck:v0.11.0 AS shellcheck
FROM mvdan/shfmt:v3.13.1 AS shfmt

FROM python:3.14.11-slim-trixie AS python-builder

SHELL ["/bin/bash", "-o", "errexit", "-o", "nounset", "-o", "pipefail", "-c"]

RUN mkdir -p /venv

COPY dependencies/requirements.txt /venv/requirements.txt

RUN --mount=type=cache,target=/root/.cache/pip \
  python -m venv /venv \
  && . /venv/bin/activate \
  && pip install -r /venv/requirements.txt

FROM node:26-trixie-slim AS npm-builder

SHELL ["/bin/bash", "-o", "errexit", "-o", "nounset", "-o", "pipefail", "-c"]

COPY dependencies/package.json dependencies/package-lock.json /
RUN --mount=type=cache,target=/root/.npm \
  npm audit \
  && npm install --strict-peer-deps

FROM python:3.14.11-trixie AS devcontainer

SHELL ["/bin/bash", "-o", "errexit", "-o", "nounset", "-o", "pipefail", "-c"]

COPY --link --from=shellcheck /bin/shellcheck /usr/bin/
COPY --link --from=shfmt /bin/shfmt /usr/bin/
COPY --link --from=terraform /bin/terraform /usr/bin/
COPY --link --from=python-builder /venv /venv
COPY --link --from=npm-builder /node_modules /node_modules

ENV PATH="${PATH}:/venv/bin"
ENV PATH="${PATH}:/node_modules/.bin"

# Quick smoke test
RUN \
  isort --version-number \
  shellcheck --version \
  && shfmt --version \
  && CHECKPOINT_DISABLE="not needed for version checks" terraform --version
