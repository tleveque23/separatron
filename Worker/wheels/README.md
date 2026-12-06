# Prebuilt wheels

Packages of the engine that PyPI has only as source code with C parts. Built
once here so that installing the engine needs no compiler (most Macs have no
Xcode command line tools). The engine installs them from GitHub by commit
(`EngineRuntime.packages`).

- `diffq-0.2.4-cp312-cp312-macosx_11_0_arm64.whl`: diffq 0.2.4 (CC BY-NC 4.0,
  Facebook Research), needed by audio-separator's Demucs. Built with:

  ```bash
  MACOSX_DEPLOYMENT_TARGET=11.0 uv build --wheel --python 3.12 --managed-python diffq-0.2.4.tar.gz
  ```
