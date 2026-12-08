# syntax=docker.io/docker/dockerfile:1.17.1

# Copyright 2022 Google Inc. All rights reserved.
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

FROM python:3.13-alpine AS builder

ENV PATH="/opt/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

RUN --mount=type=cache,target=/etc/apk/cache \
    apk add gcc musl-dev linux-headers python3-dev && \
    python3 -m venv /opt/venv

COPY requirements.txt /tmp/requirements.txt

RUN --mount=type=cache,target=/root/.cache/pip \
    pip install --upgrade pip && \
    pip install -r /tmp/requirements.txt

FROM python:3.13-alpine AS runtime

ENV PATH="/opt/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

RUN addgroup -g 10001 -S appuser && \
    adduser -u 10001 -S appuser -G appuser

COPY --link --from=builder /opt/venv /opt/venv
COPY --chown=10001:10001 logging.conf tasks.py /
COPY --chown=10001:10001 --chmod=755 run.sh /run.sh

# Expose the required Locust ports
USER 10001:10001

EXPOSE 5557 5558 8089

# Start Locust using LOCUS_OPTS environment variable
ENTRYPOINT ["/run.sh"]
