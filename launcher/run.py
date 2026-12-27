"""Validates the project and runs its original track.py on the best available device.

track.py hardcodes GPU number 7, which exists only on its authors' machine. Only that
argument is replaced, in memory; every other setting stays as written in the script.
"""

import ctypes
import faulthandler
import os
import runpy
import sys
import time
import traceback
import zipfile
from datetime import datetime
from pathlib import Path

T0 = time.perf_counter() - float(os.environ.get("LAUNCHER_SETUP_SECONDS", 0))
ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "Dist-Tracker-main" / "ultralytics"
SCRIPT = "track.py"
MIN_FREE_GPU_GB = 1.5  # the measured peak is about 0.6 GB plus the CUDA context
REPAIR_CODE = 20  # keep in sync with setup.ps1


class LauncherError(Exception):
    """A problem the user can act on; shown without a traceback."""


class Tee:
    """Writes console output to the log file as well."""

    encoding = "utf-8"

    def __init__(self, console, log):
        self.console, self.log = console, log

    def write(self, text):
        self.log.write(text)
        return self.console.write(text)

    def flush(self):
        self.console.flush()
        self.log.flush()

    def isatty(self):
        return self.console.isatty()

    def fileno(self):
        return self.console.fileno()


def check_files():
    """Fail early, with a clear message, if a required project file is absent."""
    for name in (SCRIPT, "best.pt", "__init__.py", "cfg/trackers/botsort.yaml"):
        if not (APP / name).is_file():
            raise LauncherError(f"Required file is missing: {APP / name}")
    if not zipfile.is_zipfile(APP / "best.pt"):
        raise LauncherError(f"The model file is damaged or incomplete: {APP / 'best.pt'}")
    videos = APP / "dataset" / "Videos"
    if not any(videos.glob("*.mp4")):
        raise LauncherError(f"No .mp4 videos found. Put at least one in: {videos}")


def pick_device(torch):
    """Return 0 if a real GPU computation succeeds, otherwise 'cpu'."""
    try:
        if not torch.cuda.is_available():
            raise RuntimeError("no usable NVIDIA GPU or driver was found")
        if torch.cuda.mem_get_info(0)[0] < MIN_FREE_GPU_GB * 2**30:
            raise RuntimeError("not enough free GPU memory")
        x = torch.ones(1, 3, 64, 64, device=0)
        y = torch.nn.functional.conv2d(x, torch.ones(4, 3, 3, 3, device=0))
        if y.sum().item() != 4 * 62 * 62 * 27:
            raise RuntimeError("the GPU returned a wrong result")
        gpu = torch.cuda.get_device_properties(0)
        print(f"Device: GPU 0, {gpu.name}, {gpu.total_memory / 2**30:.0f} GB, CUDA {torch.version.cuda}")
        return 0
    except Exception as e:
        print(f"WARNING: GPU unavailable ({e}). Using the CPU, which is much slower.")
        return "cpu"


def main():
    check_files()

    os.environ.update(
        YOLO_CONFIG_DIR=str(ROOT / ".runtime" / "config"),  # keep settings out of the user profile
        YOLO_AUTOINSTALL="false",  # versions come only from requirements.lock
        YOLO_OFFLINE="true",  # no update checks
        MPLBACKEND="Agg",
        FOR_DISABLE_CONSOLE_CTRL_HANDLER="1",  # let Python handle Ctrl+C, not MKL
    )
    Path(os.environ["YOLO_CONFIG_DIR"]).mkdir(parents=True, exist_ok=True)
    os.chdir(APP)
    sys.path[0] = str(APP.parent)

    print("Loading libraries ...")
    try:
        # PyTorch needs this Visual C++ DLL, which a clean Windows may lack.
        ctypes.CDLL(str(Path(sys.prefix) / "msvcp140.dll"))
        import cv2
        import lap  # noqa: F401
        import torch
        import torchvision  # noqa: F401

        import ultralytics
        from ultralytics.trackers import BOTSORT  # noqa: F401
    except (ImportError, OSError):
        traceback.print_exc()
        return REPAIR_CODE
    if Path(ultralytics.__file__).resolve().parent != APP:
        raise LauncherError(f"Wrong ultralytics package was loaded: {ultralytics.__file__}")

    device = pick_device(torch)
    runs = []
    original_track = ultralytics.YOLO.track

    def track(self, *args, **kwargs):
        kwargs["device"] = device
        first = {}

        def on_start(_):
            first.setdefault("start", time.perf_counter())
            if not runs:
                print(f"Startup time (launch to first frame): {first['start'] - T0:.1f} s")

        self.add_callback("on_predict_start", on_start)
        try:
            results = original_track(self, *args, **kwargs)
        except BaseException:
            for writer in getattr(self.predictor, "vid_writer", {}).values():
                writer.release()  # keep the partial video readable
            raise
        finally:
            self.callbacks["on_predict_start"].remove(on_start)
        seconds = time.perf_counter() - first["start"]
        predictor = self.predictor
        frames = predictor.seen
        speed = [sum(r.speed[k] for r in results) / max(frames, 1) for k in ("preprocess", "inference", "postprocess")]
        tracked = sum(r.boxes is not None and r.boxes.id is not None for r in results)
        for path in predictor.vid_writer:
            output = Path(path).with_suffix(".avi").resolve()
            video = cv2.VideoCapture(str(output))
            written = int(video.get(cv2.CAP_PROP_FRAME_COUNT)) if video.isOpened() else 0
            readable = video.read()[0]
            video.release()
            if not frames or not readable or written != frames:
                raise LauncherError(f"Output video is invalid ({written} of {frames} frames): {output}")
            runs.append((output, frames, seconds))
        print(
            f"\nVerified: {frames} frames, {tracked} with tracked objects\n"
            f"Speed: {frames / seconds:.1f} FPS end to end; model only {1000 / sum(speed):.1f} FPS "
            f"({speed[0]:.1f} + {speed[1]:.1f} + {speed[2]:.1f} ms pre/inference/post)"
        )
        return results

    # The live preview waits 1 ms per frame, which Windows rounds up to about 15 ms by default.
    # A finer timer for this process only speeds it up; Windows restores it on exit.
    ctypes.WinDLL("winmm").timeBeginPeriod(1)
    ultralytics.YOLO.track = track
    print(f"Running {SCRIPT} ...")
    runpy.run_path(SCRIPT, run_name="__main__")

    if not runs:
        raise LauncherError("The script finished but produced no video.")
    print(f"\n[SUCCESS] {len(runs)} video(s) on {'GPU' if device == 0 else 'CPU'}, total {time.perf_counter() - T0:.1f} s")
    if device == 0:
        print(f"Peak GPU memory: {torch.cuda.max_memory_reserved() / 2**30:.1f} GB")
    for output, *_ in runs:
        print(f"Result: {output}")
    return 0


if __name__ == "__main__":
    log_path = ROOT / "logs" / f"run-{datetime.now():%Y%m%d-%H%M%S}.log"
    log_path.parent.mkdir(exist_ok=True)
    with open(log_path, "w", encoding="utf-8", buffering=1) as log:
        faulthandler.enable(log)
        console = sys.stdout, sys.stderr
        sys.stdout, sys.stderr = Tee(console[0], log), Tee(console[1], log)
        try:
            code = main()
        except KeyboardInterrupt:
            print("\nStopped by user.")
            code = 130
        except LauncherError as e:
            print(f"\nERROR: {e}")
            code = 1
        except Exception as e:
            traceback.print_exc()
            print(f"\nERROR: {e}")
            if "out of memory" in str(e).lower():
                print("Close other programs and run RUN.bat again.")
            code = 1
        print(f"Log: {log_path}")
        sys.stdout.flush()
        faulthandler.disable()
        sys.stdout, sys.stderr = console
    sys.exit(code)
