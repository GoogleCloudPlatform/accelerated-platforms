# Distributed Data Processing Developer Guide

- Install
  [`pyenv`](https://github.com/pyenv/pyenv?tab=readme-ov-file#installation)

- Install the `python` version

  ```
  pyenv install 3.12.16
  ```

- Clone the repository

  ```
  git clone https://github.com/GoogleCloudPlatform/accelerated-platforms && \
  cd accelerated-platforms
  ```

- Change directory to the `src` directory

  ```
  cd container-images/cpu/mft-data-processing/ray/src
  ```

- Link the `datapreprocessing` module, the container image build copies the
  module next to the script

  ```
  ln -s ../../../../../modules/python/src/datapreprocessing datapreprocessing
  ```

- Set the local `python` version

  ```
  pyenv local 3.12.16
  ```

- Create a virtual environment

  ```
  python -m venv venv
  ```

- Activate the virtual environment

  ```
  source venv/bin/activate
  ```

- Install the requirements

  ```
  pip install --no-cache-dir -r requirements.txt
  ```

- Set the Ray Cluster to run locally

  ```
  export RAY_CLUSTER_HOST=local
  ```

- Set the project for the GCS storage buckets

  ```
  gcloud config set project "<PROJECT_ID>"
  ```

- Set the GCS storage bucket names

  ```
  export DATASET_BUCKET="<bucket containing the raw dataset>"
  export OUTPUT_BUCKET="<bucket for the processed output>"
  ```

- Run the `preprocessing_finetuning.py` script

  ```
  python preprocessing_finetuning.py
  ```

- Remove the link to the `datapreprocessing` module

  ```
  rm datapreprocessing
  ```
