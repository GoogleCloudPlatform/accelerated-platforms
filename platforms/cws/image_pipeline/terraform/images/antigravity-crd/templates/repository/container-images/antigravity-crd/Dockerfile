# syntax=docker.io/docker/dockerfile:1.17.1

# Copyright 2026 Google LLC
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

FROM $${AR_LOCATION}-docker.pkg.dev/$${AR_PROJECT_ID}/${cloudbuild_cws_image_registry_upstream_name}/base:latest AS keys-builder

RUN mkdir -p /out/keyrings /out/apt-keyrings && \
  wget -q -O - https://dl.google.com/linux/linux_signing_key.pub | gpg --dearmor -o /out/keyrings/google-chrome-keyring.gpg && \
  curl -fsSL https://us-central1-apt.pkg.dev/doc/repo-signing-key.gpg | gpg --dearmor -o /out/apt-keyrings/antigravity-repo-key.gpg

FROM $${AR_LOCATION}-docker.pkg.dev/$${AR_PROJECT_ID}/${cloudbuild_cws_image_registry_upstream_name}/base:latest AS runtime

ARG DEBIAN_FRONTEND="noninteractive"

COPY --link --from=keys-builder /out/keyrings/google-chrome-keyring.gpg /usr/share/keyrings/google-chrome-keyring.gpg
COPY --link --from=keys-builder /out/apt-keyrings/antigravity-repo-key.gpg /etc/apt/keyrings/antigravity-repo-key.gpg

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
  --mount=type=cache,target=/var/lib/apt,sharing=locked \
  rm -f /etc/apt/apt.conf.d/docker-clean && \
  echo "deb [arch=amd64 signed-by=/usr/share/keyrings/google-chrome-keyring.gpg] http://dl.google.com/linux/chrome/deb/ stable main" > /etc/apt/sources.list.d/google-chrome.list && \
  echo "deb [arch=amd64 signed-by=/usr/share/keyrings/google-chrome-keyring.gpg] http://dl.google.com/linux/chrome-remote-desktop/deb stable main" > /etc/apt/sources.list.d/chrome-remote-desktop.list && \
  echo "deb [signed-by=/etc/apt/keyrings/antigravity-repo-key.gpg] https://us-central1-apt.pkg.dev/projects/antigravity-auto-updater-dev/ antigravity-debian main" > /etc/apt/sources.list.d/antigravity.list && \
  apt-get update && \
  apt-get upgrade -y && \
  apt-get install -y --no-install-recommends \
  xvfb \
  xfce4 \
  xfce4-goodies \
  xbase-clients \
  dbus-x11 \
  psmisc \
  python3-psutil \
  xserver-xorg-video-dummy \
  google-chrome-stable \
  chrome-remote-desktop \
  antigravity

RUN --mount=type=cache,target=/root/.npm \
  npm install --global @google/gemini-cli@latest

RUN dpkg-divert --add --rename --divert /usr/bin/google-chrome-stable.real /usr/bin/google-chrome-stable && \
  echo '#!/bin/bash' > /usr/bin/google-chrome-stable && \
  echo 'exec /usr/bin/google-chrome-stable.real --no-sandbox --disable-dev-shm-usage "$@"' >> /usr/bin/google-chrome-stable && \
  chmod +x /usr/bin/google-chrome-stable && \
  echo '#!/bin/bash' > /usr/bin/systemctl && \
  echo 'echo "Mock systemctl: $@"' >> /usr/bin/systemctl && \
  echo 'exit 0' >> /usr/bin/systemctl && \
  chmod +x /usr/bin/systemctl && \
  dpkg-divert --add --rename --divert /usr/bin/antigravity.real /usr/bin/antigravity && \
  echo '#!/bin/bash' > /usr/bin/antigravity && \
  echo 'exec /usr/bin/antigravity.real --no-sandbox --disable-dev-shm-usage --disable-gpu "$@"' >> /usr/bin/antigravity && \
  chmod +x /usr/bin/antigravity

COPY --chmod=755 --from=my_context ./etc/workstation-startup.d/110_start-antigravity-crd.sh /etc/workstation-startup.d/110_start-antigravity-crd.sh
