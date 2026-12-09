# syntax=docker.io/docker/dockerfile:1.17.1

# Copyright 2024 Google LLC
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

FROM pytorch/pytorch:2.15.0-cuda13.2-cudnn9-runtime AS builder

WORKDIR /app

COPY requirements.txt /app/

RUN --mount=type=cache,target=/root/.cache/pip \
    pip wheel --wheel-dir /tmp/wheels -r /app/requirements.txt

FROM pytorch/pytorch:2.15.0-cuda13.2-cudnn9-runtime AS runtime

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt,sharing=locked \
    rm -f /etc/apt/apt.conf.d/docker-clean && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
    libgl1-mesa-glx \
    libglib2.0-0

WORKDIR /app

RUN --mount=type=bind,from=builder,source=/tmp/wheels,target=/tmp/wheels \
    --mount=type=bind,source=requirements.txt,target=/tmp/requirements.txt \
    pip install --break-system-packages --no-cache-dir --no-index --find-links=/tmp/wheels -r /tmp/requirements.txt

COPY blip2_server.py \
    logging.conf /app/

ENV PORT=8000

CMD ["sh", "-c", "gunicorn --bind=0.0.0.0:${PORT} --workers=4 'blip2_server:app'"]
