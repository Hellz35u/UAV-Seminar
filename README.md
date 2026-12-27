# UAV-Seminar

## Project Overview

This project demonstrates **Dist-Tracker**, a model that detects and tracks small unmanned aerial vehicles (UAVs) in video sequences. It includes the trained model weights, a demonstration video, and a one-click launcher for Windows.

Dist-Tracker was developed by Wang et al. and presented at the CVPR 2025 Workshops. The method, results, dataset format, and citation are in the [original Dist-Tracker documentation](Dist-Tracker-main/README.md).

## Quick Start – Windows

1. On the [repository page](https://github.com/Hellz35u/UAV-Seminar), select **Code → Download ZIP**.
2. Extract the entire ZIP file to a local folder, preferably one with a short path such as `C:\UAV`.
3. Open the extracted folder and double-click **`RUN.bat`**.
4. Wait while the environment is set up. This happens only on the first execution and requires an internet connection.
5. The model processes the included demonstration video and shows the tracking live in a window. When it finishes, `[SUCCESS]` appears with the location of the processed video.

Results are saved in `Dist-Tracker-main\ultralytics\processed_results`. To stop early, press `Ctrl+C` or close the launcher window.

Instructions in Hebrew: [INSTRUCTIONS-HE.txt](INSTRUCTIONS-HE.txt)

## Automatic Environment Setup

No manual installation of Python, Git, or the CUDA Toolkit is required, and no administrator rights are needed. `RUN.bat` automatically:

- Installs Python and all required dependencies.
- Keeps them in an isolated environment inside the project folder (`.runtime`).
- Detects a compatible NVIDIA GPU and uses it.
- Falls back to the CPU when GPU acceleration is unavailable.
- Reuses the installed dependencies on subsequent executions.

## System Requirements

| Component | Requirement |
|---|---|
| Operating system | Windows 10 or 11, 64-bit (x86-64) |
| Memory | At least 8 GB RAM (estimated minimum) |
| Free disk space | 12 GB for GPU execution, or 4 GB for CPU execution |
| Internet | Required for the first execution only |
| Graphics card | NVIDIA GPU with a compatible driver recommended, not mandatory |

## Tested Performance

Measured on one Windows 11 computer with an **NVIDIA RTX A4000 16 GB**:

| Measurement | Result |
|---|---|
| First-time dependency installation | Approximately 35 seconds |
| First execution, launch to first frame (including installation) | 57.9 seconds |
| Subsequent execution, launch to first frame | 8.5 seconds |
| Processing speed | Approximately 10 FPS |
| Demonstration frames processed | All 750 |

Results vary with hardware and internet speed. CPU execution is supported but significantly slower. Windows 10 and a separate physical computer have not yet been tested.

## Troubleshooting

- **Setup fails or is interrupted:** Check the internet connection and free disk space, then run `RUN.bat` again. Completed downloads are reused.
- **Windows shows a security warning:** Windows may warn about files downloaded from the internet. First confirm that the ZIP came from `https://github.com/Hellz35u/UAV-Seminar` or directly from the project's author. Only then select **More info → Run anyway**. If you are unsure of the source, do not run the file.
- **"GPU unavailable" message:** No action is needed; the launcher continues on the CPU. If the computer has a supported NVIDIA GPU, updating its driver may help.
- **Processing is slow:** This is expected without a compatible NVIDIA GPU. The demonstration video can take several minutes or longer on a CPU.
- **NVIDIA RTX 50 series:** The PyTorch version used here (2.4.1) does not support these GPUs, so the project is expected to run on the CPU.
- **Windows N editions:** Install **Media Feature Pack** from Windows Settings (Optional features), restart, and run `RUN.bat` again.
- **Any other error:** The launcher window shows the reason, and details are saved in the `logs` folder.
