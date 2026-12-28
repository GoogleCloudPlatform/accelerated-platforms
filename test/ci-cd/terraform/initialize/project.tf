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

data "google_project" "build" {
  project_id = var.build_project_id
}

resource "google_project_service" "build_cloudbuild_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "cloudbuild.googleapis.com"
}

resource "google_project_service" "build_cloudresourcemanager_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "cloudresourcemanager.googleapis.com"
}

resource "google_project_service" "build_cloudscheduler_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "cloudscheduler.googleapis.com"
}

resource "google_project_service" "build_containerscanning_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "containerscanning.googleapis.com"
}

resource "google_project_service" "build_iam_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "iam.googleapis.com"
}

resource "google_project_service" "build_secretmanager_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "secretmanager.googleapis.com"
}

resource "google_project_service" "build_serviceusage_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "serviceusage.googleapis.com"
}

resource "google_project_service" "build_sqladmin_googleapis_com" {
  disable_dependent_services = false
  disable_on_destroy         = false
  project                    = data.google_project.build.project_id
  service                    = "sqladmin.googleapis.com"
}
