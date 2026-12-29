# syntax=docker.io/docker/dockerfile:1.17.1

# Copyright 2025 Google LLC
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

FROM python:3.13.18-slim-trixie AS builder

ENV PATH="/opt/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

WORKDIR /workspace

RUN python -m venv /opt/venv

COPY requirements.txt /workspace/

RUN --mount=type=cache,target=/root/.cache/pip \
    pip install -r /workspace/requirements.txt && \
    opentelemetry-bootstrap -a install

FROM python:3.13.18-slim-trixie AS runtime

ENV PATH="/opt/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

RUN groupadd --gid 10001 appuser && \
    useradd --uid 10001 --gid 10001 --create-home --shell /usr/sbin/nologin appuser
RUN mkdir -p /workspace && chown 10001:10001 /workspace

WORKDIR /workspace

COPY --link --from=builder /opt/venv /opt/venv
COPY --chown=10001:10001 alloydb_connect.py \
    backend_service.py \
    generate_embeddings.py \
    logging.conf \
    prompt_helper.py \
    rerank.py \
    semantic_search.py \
    /workspace/

USER 10001:10001

ENTRYPOINT ["opentelemetry-instrument", "python", "backend_service.py"]
