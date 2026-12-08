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

FROM python:3.12.16-slim-bookworm AS builder

ENV PATH="/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

RUN --mount=type=cache,target=/root/.cache/pip \
    pip install --upgrade pip && \
    python -m venv /venv

COPY --from=primary requirements.txt /venv/requirements.txt

RUN --mount=type=cache,target=/root/.cache/pip \
    pip install -r /venv/requirements.txt

FROM python:3.12.16-slim-bookworm AS runtime

ENV PATH="/venv/bin:${PATH}"
ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

COPY --link --from=builder /venv /venv
COPY --from=primary logging.conf preprocessing_finetuning.py /app/
COPY --from=data-processing datapreprocessing/*.py /app/datapreprocessing/

WORKDIR /app

CMD ["python", "preprocessing_finetuning.py"]
