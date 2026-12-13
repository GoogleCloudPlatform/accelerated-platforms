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

FROM python:3.14.11-slim-trixie AS builder

ENV PATH="/opt/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

WORKDIR /app

RUN python -m venv /opt/venv

COPY requirements.txt .
RUN --mount=type=cache,target=/root/.cache/pip \
    pip install -r requirements.txt

FROM python:3.14.11-slim-trixie AS runtime

ENV PATH="/opt/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

RUN groupadd --gid 10001 appuser && \
    useradd --uid 10001 --gid 10001 --create-home --shell /usr/sbin/nologin appuser
RUN mkdir -p /app && chown 10001:10001 /app

WORKDIR /app

ARG MODEL_NAME

COPY --link --from=builder /opt/venv /opt/venv
COPY --chown=10001:10001 gradio_app.py logging.conf .

# Expose Gradio's default port
USER 10001:10001

EXPOSE 7860

# Environment variable for Gateway (will be overridden by K8s)
ENV GATEWAY_URL="http://localhost:8000"

# Environment variable for the model to use
ENV MODEL=${MODEL_NAME}

CMD ["python", "gradio_app.py"]
