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

resource "google_cloudbuild_trigger" "acp_ci_cd_docker_builder_image" {
  filename = "test/ci-cd/cloudbuild/ci-cd/docker-builder-image.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/ci-cd/docker-builder-image.yaml",
    "test/ci-cd/container_images/docker-builder/**",
  ]
  location        = var.build_location
  name            = "acp-ci-cd-docker-builder-image"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }
}

resource "google_cloudbuild_trigger" "acp_ci_cd_project_cleaner" {
  location        = var.build_location
  name            = "acp-ci-cd-project-cleaner"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  git_file_source {
    path       = "test/ci-cd/cloudbuild/ci-cd/project-cleaner.yaml"
    repository = google_cloudbuildv2_repository.accelerated_platforms.id
    revision   = "refs/heads/main"
    repo_type  = "GITHUB"
  }

  source_to_build {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id
    ref        = "refs/heads/main"
    repo_type  = "GITHUB"
  }

  substitutions = {
    _DEBUG = "false"
    _HOURS = "6"
  }
}

resource "google_cloudbuild_trigger" "acp_ci_cd_runner_image" {
  filename = "test/ci-cd/cloudbuild/ci-cd/runner-image.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/ci-cd/runner-image.yaml",
    "test/ci-cd/container_images/runner/**",
  ]
  location        = var.build_location
  name            = "acp-ci-cd-runner-image"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }
}

###################################################################################################

resource "google_cloudbuild_trigger" "acp_ci_cd_terraform" {
  filename = "test/ci-cd/cloudbuild/acp-ci-cd-terraform.yaml"
  ignored_files = [
    "test/ci-cd/terraform/README.md",
  ]
  included_files = [
    "test/ci-cd/cloudbuild/acp-ci-cd-terraform.yaml",
    "test/ci-cd/terraform/**",
  ]
  location        = var.build_location
  name            = "acp-ci-cd-terraform"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

resource "google_cloudbuild_trigger" "container_image_async_load_generator_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/async-load-generator/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/async-load-generator/**",
    "test/ci-cd/cloudbuild/container-images/cpu/async-load-generator/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-async-load-generator-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_async_pubsub_subscriber_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/async-pubsub-subscriber/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/async-pubsub-subscriber/**",
    "test/ci-cd/cloudbuild/container-images/cpu/async-pubsub-subscriber/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-async-pubsub-subscriber-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_diffusers_flux_build" {
  filename = "test/ci-cd/cloudbuild/container-images/gpu/diffusers-flux/cloudbuild.yaml"
  included_files = [
    "container-images/gpu/diffusers-flux/**",
    "test/ci-cd/cloudbuild/container-images/gpu/diffusers-flux/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-diffusers-flux-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_dynamo_trtllm_build" {
  filename = "test/ci-cd/cloudbuild/container-images/gpu/dynamo-trtllm/cloudbuild.yaml"
  included_files = [
    "container-images/gpu/dynamo-trtllm/**",
    "test/ci-cd/cloudbuild/container-images/gpu/dynamo-trtllm/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-dynamo-trtllm-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_k6_benchmark_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/k6-benchmark/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/k6-benchmark/**",
    "test/ci-cd/cloudbuild/container-images/cpu/k6-benchmark/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-k6-benchmark-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_max_diffusion_sdxl_build" {
  filename = "test/ci-cd/cloudbuild/container-images/tpu/max-diffusion-sdxl/cloudbuild.yaml"
  included_files = [
    "container-images/tpu/max-diffusion-sdxl/**",
    "test/ci-cd/cloudbuild/container-images/tpu/max-diffusion-sdxl/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-max-diffusion-sdxl-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_mft_data_preparation_gemma_it_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/mft-data-preparation/gemma-it/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/mft-data-preparation/gemma-it/**",
    "modules/python/src/datapreparation/**",
    "test/ci-cd/cloudbuild/container-images/cpu/mft-data-preparation/gemma-it/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-mft-data-preparation-gemma-it-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_mft_data_processing_ray_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/mft-data-processing/ray/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/mft-data-processing/ray/**",
    "test/ci-cd/cloudbuild/container-images/cpu/mft-data-processing/ray/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-mft-data-processing-ray-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_mft_fine_tuning_pytorch_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/mft-fine-tuning/pytorch/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/mft-fine-tuning/pytorch/**",
    "test/ci-cd/cloudbuild/container-images/cpu/mft-fine-tuning/pytorch/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-mft-fine-tuning-pytorch-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_mft_model_evaluation_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/mft-model-evaluation/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/mft-model-evaluation/**",
    "test/ci-cd/cloudbuild/container-images/cpu/mft-model-evaluation/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-mft-model-evaluation-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_offline_batch_dataset_downloader_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/offline-batch-dataset-downloader/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/offline-batch-dataset-downloader/**",
    "test/ci-cd/cloudbuild/container-images/cpu/offline-batch-dataset-downloader/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-offline-batch-dataset-downloader-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_offline_batch_worker_build" {
  filename = "test/ci-cd/cloudbuild/container-images/cpu/offline-batch-worker/cloudbuild.yaml"
  included_files = [
    "container-images/cpu/offline-batch-worker/**",
    "test/ci-cd/cloudbuild/container-images/cpu/offline-batch-worker/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-offline-batch-worker-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "container_image_sglang_diffusers_build" {
  filename = "test/ci-cd/cloudbuild/container-images/gpu/sglang-diffusers/cloudbuild.yaml"
  included_files = [
    "container-images/gpu/sglang-diffusers/**",
    "test/ci-cd/cloudbuild/container-images/gpu/sglang-diffusers/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "container-image-sglang-diffusers-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}


###################################################################################################

# Build-only checks for container images outside container-images/

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_agent_substrate_demo_app_build" {
  filename = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/agent-substrate-security-demo/app-build.yaml"
  included_files = [
    "platforms/gke/base/use-cases/agent-substrate-security-demo/app/**",
    "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/agent-substrate-security-demo/app-build.yaml",
  ]
  location        = var.build_location
  name            = "platforms-gke-base-uc-agent-substrate-demo-app-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_federated_learning_nvflare_tff_build" {
  filename = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/federated-learning/nvflare-tff-build.yaml"
  included_files = [
    "platforms/gke/base/use-cases/federated-learning/examples/nvflare-tff/container-image/**",
    "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/federated-learning/nvflare-tff-build.yaml",
  ]
  location        = var.build_location
  name            = "platforms-gke-base-uc-federated-learning-nvflare-tff-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_comfyui_nvidia_build" {
  filename = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/inference-ref-arch/comfyui-nvidia-build.yaml"
  included_files = [
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/comfyui/src/**",
    "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/inference-ref-arch/comfyui-nvidia-build.yaml",
  ]
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-comfyui-nvidia-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_llmd_initialize_build" {
  filename = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/inference-ref-arch/llmd-initialize-build.yaml"
  included_files = [
    "platforms/gke/base/use-cases/inference-ref-arch/examples/llmd/initialize/src/**",
    "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/inference-ref-arch/llmd-initialize-build.yaml",
  ]
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-llmd-initialize-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "projects_workflow_api_build" {
  filename = "test/ci-cd/cloudbuild/projects/workflow-api/cloudbuild.yaml"
  included_files = [
    "projects/workflow-api/**",
    "test/ci-cd/cloudbuild/projects/workflow-api/cloudbuild.yaml",
  ]
  location        = var.build_location
  name            = "projects-workflow-api-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_inf_batch_inference_build" {
  filename = "test/ci-cd/cloudbuild/uc-inf-batch-inference-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-inf-batch-inference-build.yaml",
    "use-cases/inferencing/batch-inference/src/**",
  ]
  location        = var.build_location
  name            = "uc-inf-batch-inference-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_inf_benchmark_build" {
  filename = "test/ci-cd/cloudbuild/uc-inf-benchmark-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-inf-benchmark-build.yaml",
    "use-cases/inferencing/benchmark/src/**",
  ]
  location        = var.build_location
  name            = "uc-inf-benchmark-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_mftp_data_prep_gemma_it_build" {
  filename = "test/ci-cd/cloudbuild/uc-mftp-data-prep-gemma-it-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-mftp-data-prep-gemma-it-build.yaml",
    "use-cases/model-fine-tuning-pipeline/data-preparation/gemma-it/src/**",
  ]
  location        = var.build_location
  name            = "uc-mftp-data-prep-gemma-it-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_mftp_data_proc_ray_build" {
  filename = "test/ci-cd/cloudbuild/uc-mftp-data-proc-ray-build.yaml"
  included_files = [
    "modules/python/src/datapreprocessing/**",
    "test/ci-cd/cloudbuild/uc-mftp-data-proc-ray-build.yaml",
    "use-cases/model-fine-tuning-pipeline/data-processing/ray/src/**",
  ]
  location        = var.build_location
  name            = "uc-mftp-data-proc-ray-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_mftp_ft_pytorch_build" {
  filename = "test/ci-cd/cloudbuild/uc-mftp-ft-pytorch-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-mftp-ft-pytorch-build.yaml",
    "use-cases/model-fine-tuning-pipeline/fine-tuning/pytorch/src/**",
  ]
  location        = var.build_location
  name            = "uc-mftp-ft-pytorch-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_mftp_model_eval_build" {
  filename = "test/ci-cd/cloudbuild/uc-mftp-model-eval-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-mftp-model-eval-build.yaml",
    "use-cases/model-fine-tuning-pipeline/model-eval/src/**",
  ]
  location        = var.build_location
  name            = "uc-mftp-model-eval-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_rag_alloy_db_setup_build" {
  filename = "test/ci-cd/cloudbuild/uc-rag-alloy-db-setup-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-rag-alloy-db-setup-build.yaml",
    "use-cases/rag-pipeline/alloy-db-setup/src/**",
  ]
  location        = var.build_location
  name            = "uc-rag-alloy-db-setup-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_rag_backend_build" {
  filename = "test/ci-cd/cloudbuild/uc-rag-backend-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-rag-backend-build.yaml",
    "use-cases/rag-pipeline/backend/src/**",
  ]
  location        = var.build_location
  name            = "uc-rag-backend-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_rag_data_proc_ray_build" {
  filename = "test/ci-cd/cloudbuild/uc-rag-data-proc-ray-build.yaml"
  included_files = [
    "modules/python/src/datapreprocessing/**",
    "test/ci-cd/cloudbuild/uc-rag-data-proc-ray-build.yaml",
    "use-cases/rag-pipeline/data-preprocessing/src/**",
  ]
  location        = var.build_location
  name            = "uc-rag-data-proc-ray-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_rag_frontend_build" {
  filename = "test/ci-cd/cloudbuild/uc-rag-frontend-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-rag-frontend-build.yaml",
    "use-cases/rag-pipeline/frontend/src/**",
  ]
  location        = var.build_location
  name            = "uc-rag-frontend-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

resource "google_cloudbuild_trigger" "uc_rag_multimodal_embedding_build" {
  filename = "test/ci-cd/cloudbuild/uc-rag-multimodal-embedding-build.yaml"
  included_files = [
    "test/ci-cd/cloudbuild/uc-rag-multimodal-embedding-build.yaml",
    "use-cases/rag-pipeline/embedding-models/multimodal-embedding/src/**",
  ]
  location        = var.build_location
  name            = "uc-rag-multimodal-embedding-build"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }
}

###################################################################################################

locals {
  platforms_cws_scripts_all_cb_yaml = "test/ci-cd/cloudbuild/platforms/cws/scripts-all.yaml"
  platforms_cws_scripts_all_ignore = [
    "platforms/cws/README.md",
  ]
  platforms_cws_scripts_all_include = [
    "platforms/cws/**",
    "test/ci-cd/scripts/cloudbuild/wait_for_builds.sh",
    "test/ci-cd/scripts/delete_project.sh",
    local.platforms_cws_scripts_all_cb_yaml,
  ]
  platforms_cws_scripts_all_name = "platforms-cws-scripts-all"
}

resource "google_cloudbuild_trigger" "platforms_cws_scripts_all" {
  filename        = local.platforms_cws_scripts_all_cb_yaml
  ignored_files   = local.platforms_cws_scripts_all_ignore
  included_files  = local.platforms_cws_scripts_all_include
  location        = var.build_location
  name            = local.platforms_cws_scripts_all_name
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_cws_scripts_all_push" {
  filename        = local.platforms_cws_scripts_all_cb_yaml
  ignored_files   = local.platforms_cws_scripts_all_ignore
  included_files  = local.platforms_cws_scripts_all_include
  location        = var.build_location
  name            = "${local.platforms_cws_scripts_all_name}-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

resource "google_cloudbuild_trigger" "platforms_gke_aiml_playground_terraform" {
  filename = "test/ci-cd/cloudbuild/platforms-gke-aiml-playground-terraform.yaml"
  ignored_files = [
    "platforms/gke-aiml/playground/README.md",
  ]
  included_files = [
    "platforms/gke-aiml/playground/**",
    "test/ci-cd/cloudbuild/platforms-gke-aiml-playground-terraform.yaml",
    "test/ci-cd/scripts/delete_project.sh",
    "test/scripts/helpers/playground_config.sh",
    "test/scripts/helpers/terraform_destroy.sh",
  ]
  location        = var.build_location
  name            = "platforms-gke-aiml-playground-terraform"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_ap_full_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/ap-full-scripts.yaml"
  platforms_gke_base_core_ap_full_scripts_ignore = [
    "platforms/gke/base/core/deploy-ap.sh",
    "platforms/gke/base/core/deploy-standard.sh",
    "platforms/gke/base/core/README.md",
    "platforms/gke/base/core/teardown-ap.sh",
    "platforms/gke/base/core/teardown-standard.sh",
  ]
  platforms_gke_base_core_ap_full_scripts_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/**",
    "platforms/gke/base/scripts/container_cluster/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    "test/ci-cd/scripts/platforms/gke/base/core/ap-full-deploy.sh",
    "test/ci-cd/scripts/platforms/gke/base/core/ap-full-teardown.sh",
    local.platforms_gke_base_core_ap_full_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_ap_full_scripts" {
  filename        = local.platforms_gke_base_core_ap_full_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_ap_full_scripts_ignore
  included_files  = local.platforms_gke_base_core_ap_full_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-ap-full-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_ap_full_scripts_push" {
  filename        = local.platforms_gke_base_core_ap_full_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_ap_full_scripts_ignore
  included_files  = local.platforms_gke_base_core_ap_full_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-ap-full-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_full_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/standard-full-scripts.yaml"
  platforms_gke_base_core_full_scripts_ignore = [
    "platforms/gke/base/core/deploy-ap.sh",
    "platforms/gke/base/core/deploy-standard.sh",
    "platforms/gke/base/core/README.md",
    "platforms/gke/base/core/teardown-ap.sh",
    "platforms/gke/base/core/teardown-standard.sh",
  ]
  platforms_gke_base_core_full_scripts_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/**",
    "platforms/gke/base/scripts/container_cluster/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    "test/ci-cd/scripts/platforms/gke/base/core/standard-full-deploy.sh",
    "test/ci-cd/scripts/platforms/gke/base/core/standard-full-teardown.sh",
    local.platforms_gke_base_core_full_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_full_scripts" {
  filename        = local.platforms_gke_base_core_full_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_full_scripts_ignore
  included_files  = local.platforms_gke_base_core_full_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-full-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_full_scripts_push" {
  filename        = local.platforms_gke_base_core_full_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_full_scripts_ignore
  included_files  = local.platforms_gke_base_core_full_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-full-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_initialize_terraform_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/initialize.yaml"
  platforms_gke_base_core_initialize_terraform_ignore = [
  ]
  platforms_gke_base_core_initialize_terraform_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    "test/ci-cd/scripts/terraservice/configure_environment.sh",
    local.platforms_gke_base_core_initialize_terraform_cb_yaml,
  ]

}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_initialize_terraform" {
  filename        = local.platforms_gke_base_core_initialize_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_initialize_terraform_ignore
  included_files  = local.platforms_gke_base_core_initialize_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-initialize-terraform"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_initialize_terraform_push" {
  filename        = local.platforms_gke_base_core_initialize_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_initialize_terraform_ignore
  included_files  = local.platforms_gke_base_core_initialize_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-initialize-terraform-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_pod_snapshots_terraform_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/pod-snapshots.yaml"
  platforms_gke_base_core_pod_snapshots_terraform_ignore = [
  ]
  platforms_gke_base_core_pod_snapshots_terraform_include = [
    "platforms/gke/base/_shared_config/cluster_variables.tf",
    "platforms/gke/base/_shared_config/outputs.tf",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    "test/ci-cd/scripts/terraservice/configure_environment.sh",
    local.platforms_gke_base_core_pod_snapshots_terraform_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_pod_snapshots_terraform" {
  filename        = local.platforms_gke_base_core_pod_snapshots_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_pod_snapshots_terraform_ignore
  included_files  = local.platforms_gke_base_core_pod_snapshots_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-pod-snapshots-terraform"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_pod_snapshots_terraform_push" {
  filename        = local.platforms_gke_base_core_pod_snapshots_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_pod_snapshots_terraform_ignore
  included_files  = local.platforms_gke_base_core_pod_snapshots_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-pod-snapshots-terraform-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_ap_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/ap-scripts.yaml"
  platforms_gke_base_core_ap_scripts_ignore = [
  ]
  platforms_gke_base_core_ap_scripts_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster_ap/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/deploy-ap.sh",
    "platforms/gke/base/core/gke_enterprise/fleet_membership/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/core/teardown-ap.sh",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/pathways/**",
    "platforms/gke/base/scripts/container_cluster/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    local.platforms_gke_base_core_ap_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_ap_scripts" {
  filename        = local.platforms_gke_base_core_ap_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_ap_scripts_ignore
  included_files  = local.platforms_gke_base_core_ap_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-ap-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_ap_scripts_push" {
  filename        = local.platforms_gke_base_core_ap_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_ap_scripts_ignore
  included_files  = local.platforms_gke_base_core_ap_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-ap-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/standard-scripts.yaml"
  platforms_gke_base_core_scripts_ignore = [
  ]
  platforms_gke_base_core_scripts_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/container_node_pool/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/deploy-standard.sh",
    "platforms/gke/base/core/gke_enterprise/fleet_membership/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/core/teardown-standard.sh",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/pathways/**",
    "platforms/gke/base/scripts/container_cluster/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    local.platforms_gke_base_core_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_scripts" {
  filename        = local.platforms_gke_base_core_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_scripts_ignore
  included_files  = local.platforms_gke_base_core_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_scripts_push" {
  filename        = local.platforms_gke_base_core_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_core_scripts_ignore
  included_files  = local.platforms_gke_base_core_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-core-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/tutorials/hf-gpu-model/scripts-ap.yaml"
  platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_ignore = [
  ]
  platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster_ap/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/huggingface/hub_downloader/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/pathways/**",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/tutorials/hf-gpu-model/deploy-ap.sh",
    "platforms/gke/base/tutorials/hf-gpu-model/teardown-ap.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/**",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/online_gpu/**",
    local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_cb_yaml,
  ]
  platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_name = "platforms-gke-base-tutorials-hf-gpu-model-scripts-ap"
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_gpu_model_scripts_ap" {
  filename        = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_include
  location        = var.build_location
  name            = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_name
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_push" {
  filename        = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_include
  location        = var.build_location
  name            = "${local.platforms_gke_base_tutorials_hf_gpu_model_scripts_ap_name}-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/tutorials/hf-gpu-model/scripts-standard.yaml"
  platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_ignore = [
  ]
  platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/huggingface/hub_downloader/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/pathways/**",
    "platforms/gke/base/tutorials/hf-gpu-model/deploy-standard.sh",
    "platforms/gke/base/tutorials/hf-gpu-model/teardown-standard.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/**",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/online_gpu/**",
    local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_cb_yaml,
  ]
  platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_name = "platforms-gke-base-tutorials-hf-gpu-model-scripts-standard"
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_gpu_model_scripts_standard" {
  filename        = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_include
  location        = var.build_location
  name            = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_name
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_push" {
  filename        = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_include
  location        = var.build_location
  name            = "${local.platforms_gke_base_tutorials_hf_gpu_model_scripts_standard_name}-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/tutorials/hf-tpu-model/scripts-ap.yaml"
  platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_ignore = [
  ]
  platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster_ap/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/huggingface/hub_downloader/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/pathways/**",
    "platforms/gke/base/tutorials/hf-tpu-model/deploy-ap.sh",
    "platforms/gke/base/tutorials/hf-tpu-model/teardown-ap.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/**",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-tpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/online_tpu/**",
    local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_cb_yaml,
  ]
  platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_name = "platforms-gke-base-tutorials-hf-tpu-model-scripts-ap"
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_tpu_model_scripts_ap" {
  filename        = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_include
  location        = var.build_location
  name            = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_name
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_push" {
  filename        = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_include
  location        = var.build_location
  name            = "${local.platforms_gke_base_tutorials_hf_tpu_model_scripts_ap_name}-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/tutorials/hf-tpu-model/scripts-standard.yaml"
  platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_ignore = [
  ]
  platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/huggingface/hub_downloader/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/pathways/**",
    "platforms/gke/base/tutorials/hf-tpu-model/deploy-standard.sh",
    "platforms/gke/base/tutorials/hf-tpu-model/teardown-standard.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/**",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-tpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/online_tpu/**",
    local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_cb_yaml,
  ]
  platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_name = "platforms-gke-base-tutorials-hf-tpu-model-scripts-standard"
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_tpu_model_scripts_standard" {
  filename        = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_include
  location        = var.build_location
  name            = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_name
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_push" {
  filename        = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_cb_yaml
  ignored_files   = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_ignore
  included_files  = local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_include
  location        = var.build_location
  name            = "${local.platforms_gke_base_tutorials_hf_tpu_model_scripts_standard_name}-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_workloads_terraform_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/workloads.yaml"
  platforms_gke_base_core_workloads_terraform_ignore = [
  ]
  platforms_gke_base_core_workloads_terraform_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/workloads/**",
    "platforms/gke/base/scripts/container_cluster/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    "test/ci-cd/scripts/terraservice/configure_environment.sh",
    local.platforms_gke_base_core_workloads_terraform_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_workloads_terraform" {
  filename        = local.platforms_gke_base_core_workloads_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_workloads_terraform_ignore
  included_files  = local.platforms_gke_base_core_workloads_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-workloads-terraform"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_workloads_terraform_push" {
  filename        = local.platforms_gke_base_core_workloads_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_workloads_terraform_ignore
  included_files  = local.platforms_gke_base_core_workloads_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-workloads-terraform-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_sandbox_terraform_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/sandbox.yaml"
  platforms_gke_base_core_sandbox_terraform_ignore = [
  ]
  platforms_gke_base_core_sandbox_terraform_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/container_cluster_ap/**",
    "platforms/gke/base/core/container_node_pool/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/workloads/agent_sandbox/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/scripts/container_cluster/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    "test/ci-cd/scripts/terraservice/configure_environment.sh",
    local.platforms_gke_base_core_sandbox_terraform_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_sandbox_terraform" {
  filename        = local.platforms_gke_base_core_sandbox_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_sandbox_terraform_ignore
  included_files  = local.platforms_gke_base_core_sandbox_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-sandbox-terraform"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_sandbox_terraform_push" {
  filename        = local.platforms_gke_base_core_sandbox_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_sandbox_terraform_ignore
  included_files  = local.platforms_gke_base_core_sandbox_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-sandbox-terraform-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_core_substrate_terraform_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/core/substrate.yaml"
  platforms_gke_base_core_substrate_terraform_ignore = [
  ]
  platforms_gke_base_core_substrate_terraform_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/container_cluster_ap/**",
    "platforms/gke/base/core/container_node_pool/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/workloads/agent_substrate/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/scripts/container_cluster/**",
    "test/ci-cd/scripts/cloudbuild/select_best_ci_region.sh",
    "test/ci-cd/scripts/delete_project.sh",
    "test/ci-cd/scripts/terraservice/configure_environment.sh",
    local.platforms_gke_base_core_substrate_terraform_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_substrate_terraform" {
  filename        = local.platforms_gke_base_core_substrate_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_substrate_terraform_ignore
  included_files  = local.platforms_gke_base_core_substrate_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-substrate-terraform"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_core_substrate_terraform_push" {
  filename        = local.platforms_gke_base_core_substrate_terraform_cb_yaml
  ignored_files   = local.platforms_gke_base_core_substrate_terraform_ignore
  included_files  = local.platforms_gke_base_core_substrate_terraform_include
  location        = var.build_location
  name            = "platforms-gke-base-core-substrate-terraform-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_uc_federated_learning_standard_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/federated-learning/standard-scripts.yaml"
  platforms_gke_base_uc_federated_learning_standard_scripts_ignore = [
  ]
  platforms_gke_base_uc_federated_learning_standard_scripts_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/cloudbuild/initialize/**",
    "platforms/gke/base/core/gke_enterprise/configmanagement/oci/**",
    "platforms/gke/base/core/gke_enterprise/fleet_membership/**",
    "platforms/gke/base/core/gke_enterprise/policycontroller/**",
    "platforms/gke/base/core/gke_enterprise/servicemesh/**",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/use-cases/federated-learning/common.sh",
    "platforms/gke/base/use-cases/federated-learning/deploy.sh",
    "platforms/gke/base/use-cases/federated-learning/teardown.sh",
    "platforms/gke/base/use-cases/federated-learning/terraform/_shared_config",
    "platforms/gke/base/use-cases/federated-learning/terraform/cloud_storage/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/config_management/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/container_image_repository/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/container_node_pool/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/firewall/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/initialize/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/key_management_service/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/private_google_access/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/service_account/**",
    local.platforms_gke_base_uc_federated_learning_standard_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_federated_learning_standard_scripts" {
  filename        = local.platforms_gke_base_uc_federated_learning_standard_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_federated_learning_standard_scripts_ignore
  included_files  = local.platforms_gke_base_uc_federated_learning_standard_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-federated-learning-standard-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_federated_learning_standard_scripts_push" {
  filename        = local.platforms_gke_base_uc_federated_learning_standard_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_federated_learning_standard_scripts_ignore
  included_files  = local.platforms_gke_base_uc_federated_learning_standard_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-federated-learning-standard-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/federated-learning/standard-scripts-cross-device.yaml"
  platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_ignore = [
  ]
  platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/cloudbuild/initialize/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/custom_metrics_adapter/**",
    "platforms/gke/base/core/workloads/inference_gateway/**",
    "platforms/gke/base/core/workloads/jobset/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/lws/**",
    "platforms/gke/base/core/workloads/priority_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/use-cases/federated-learning/common.sh",
    "platforms/gke/base/use-cases/federated-learning/deploy.sh",
    "platforms/gke/base/use-cases/federated-learning/teardown.sh",
    "platforms/gke/base/use-cases/federated-learning/terraform/_shared_config",
    "platforms/gke/base/use-cases/federated-learning/terraform/initialize/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/service_account/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/key_management_service/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/config_management/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/firewall/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/container_image_repository/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/private_google_access/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/container_node_pool/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/cloud_storage/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/build_workload_images/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/network/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/pubsub/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/spanner/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/secret_manager/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/confidential_space/**",
    "platforms/gke/base/use-cases/federated-learning/terraform/example_cross_device/**",
    "platforms/gke/base/use-cases/federated-learning/examples/cross-device/deploy.sh",
    "platforms/gke/base/use-cases/federated-learning/examples/cross-device/setup-environment.sh",
    "platforms/gke/base/use-cases/federated-learning/examples/cross-device/teardown.sh",
    local.platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_federated_learning_cross_device_standard_scripts" {
  filename        = local.platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_ignore
  included_files  = local.platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-fl-cross-device-standard-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_push" {
  filename        = local.platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_ignore
  included_files  = local.platforms_gke_base_uc_federated_learning_cross_device_standard_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-fl-cross-device-standard-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_uc_inference_ref_arch_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/inference-ref-arch/standard-scripts.yaml"
  platforms_gke_base_uc_inference_ref_arch_scripts_ignore = [
  ]
  platforms_gke_base_uc_inference_ref_arch_scripts_include = [
    "platforms/gke/base/_shared_config/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/huggingface/hub_downloader/**",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/custom_metrics_adapter/**",
    "platforms/gke/base/core/workloads/inference_gateway/**",
    "platforms/gke/base/core/workloads/jobset/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/workloads/lws/**",
    "platforms/gke/base/core/workloads/priority_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/deploy-standard.sh",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/core/teardown-standard.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/model-download/**",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-gpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/kubernetes-manifests/online-inference-tpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/_shared_config/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/initialize/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/online_gpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/online_tpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/batch_gpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/offline_batch_gpu/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/deploy.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/deploy-standard.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-standard.sh",
    local.platforms_gke_base_uc_inference_ref_arch_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_scripts" {
  filename        = local.platforms_gke_base_uc_inference_ref_arch_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_inference_ref_arch_scripts_ignore
  included_files  = local.platforms_gke_base_uc_inference_ref_arch_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_scripts_push" {
  filename        = local.platforms_gke_base_uc_inference_ref_arch_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_inference_ref_arch_scripts_ignore
  included_files  = local.platforms_gke_base_uc_inference_ref_arch_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/inference-ref-arch/standard-scripts-comfyui.yaml"
  platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_ignore = [
  ]
  platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_include = [
    "modules/python/src/custom_nodes/**",
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/custom_metrics_adapter/**",
    "platforms/gke/base/core/workloads/inference_gateway/**",
    "platforms/gke/base/core/workloads/priority_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/cloud_storage/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/comfyui/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/initialize/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/deploy-comfyui.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-comfyui.sh",
    "test/ci-cd/scripts/comfyui/**",
    local.platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_comfyui_scripts" {
  filename        = local.platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_ignore
  included_files  = local.platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-comfyui-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_push" {
  filename        = local.platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_ignore
  included_files  = local.platforms_gke_base_uc_inference_ref_arch_comfyui_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-comfyui-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_uc_inference_ref_arch_llmd_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/inference-ref-arch/standard-scripts-llmd.yaml"
  platforms_gke_base_uc_inference_ref_arch_llmd_scripts_ignore = [
  ]
  platforms_gke_base_uc_inference_ref_arch_llmd_scripts_include = [
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/workloads/auto_monitoring/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/custom_metrics_adapter/**",
    "platforms/gke/base/core/workloads/inference_gateway/**",
    "platforms/gke/base/core/workloads/priority_class/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/cloud_storage/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/llmd/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/initialize/**",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/deploy-llmd.sh",
    "platforms/gke/base/use-cases/inference-ref-arch/terraform/teardown-llmd.sh",

    local.platforms_gke_base_uc_inference_ref_arch_llmd_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_llmd_scripts" {
  filename        = local.platforms_gke_base_uc_inference_ref_arch_llmd_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_inference_ref_arch_llmd_scripts_ignore
  included_files  = local.platforms_gke_base_uc_inference_ref_arch_llmd_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-llmd-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_inference_ref_arch_llmd_scripts_push" {
  filename        = local.platforms_gke_base_uc_inference_ref_arch_llmd_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_inference_ref_arch_llmd_scripts_ignore
  included_files  = local.platforms_gke_base_uc_inference_ref_arch_llmd_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-inference-ref-arch-llmd-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

###################################################################################################

locals {
  platforms_gke_base_uc_training_ref_arch_standard_scripts_cb_yaml = "test/ci-cd/cloudbuild/platforms/gke/base/use-cases/training-ref-arch/standard-scripts.yaml"
  platforms_gke_base_uc_training_ref_arch_standard_scripts_ignore = [
  ]
  platforms_gke_base_uc_training_ref_arch_standard_scripts_include = [
    "platforms/gke/base/core/container_cluster/**",
    "platforms/gke/base/core/networking/**",
    "platforms/gke/base/core/custom_compute_class/**",
    "platforms/gke/base/core/huggingface/initialize/**",
    "platforms/gke/base/core/initialize/**",
    "platforms/gke/base/core/workloads/cluster_credentials/**",
    "platforms/gke/base/core/workloads/kueue/**",
    "platforms/gke/base/core/deploy.sh",
    "platforms/gke/base/core/teardown.sh",
    "platforms/gke/base/use-cases/training-ref-arch/kubernetes-manifests/model-fine-tuning/**",
    "platforms/gke/base/use-cases/training_ref_arch/terraform/initialize/**",
    "platforms/gke/base/use-cases/training_ref_arch/terraform/model_fine_tuning/**",
    "platforms/gke/base/use-cases/training_ref_arch/terraform/deploy-standard.sh",
    "platforms/gke/base/use-cases/training_ref_arch/terraform/teardown-standard.sh",
    local.platforms_gke_base_uc_training_ref_arch_standard_scripts_cb_yaml,
  ]
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_training_ref_arch_standard_scripts" {
  filename        = local.platforms_gke_base_uc_training_ref_arch_standard_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_training_ref_arch_standard_scripts_ignore
  included_files  = local.platforms_gke_base_uc_training_ref_arch_standard_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-training-ref-arch-standard-scripts"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    pull_request {
      branch          = "^main$|^int-"
      comment_control = "COMMENTS_ENABLED_FOR_EXTERNAL_CONTRIBUTORS_ONLY"
      invert_regex    = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}

resource "google_cloudbuild_trigger" "platforms_gke_base_uc_training_ref_arch_standard_scripts_push" {
  filename        = local.platforms_gke_base_uc_training_ref_arch_standard_scripts_cb_yaml
  ignored_files   = local.platforms_gke_base_uc_training_ref_arch_standard_scripts_ignore
  included_files  = local.platforms_gke_base_uc_training_ref_arch_standard_scripts_include
  location        = var.build_location
  name            = "platforms-gke-base-uc-training-ref-arch-standard-scripts-push"
  project         = data.google_project.build.project_id
  service_account = google_service_account.integration.id

  repository_event_config {
    repository = google_cloudbuildv2_repository.accelerated_platforms.id

    push {
      branch       = "^main$"
      invert_regex = false
    }
  }

  substitutions = {
    _IAP_DOMAIN       = "accelerated-platforms.joonix.net"
    _WAIT_FOR_TRIGGER = google_cloudbuild_trigger.acp_ci_cd_runner_image.trigger_id
  }
}
