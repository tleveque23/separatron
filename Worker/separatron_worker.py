#!/usr/bin/env python3
"""Separatron worker.

Reads a job as JSON on stdin (WorkerJob in SeparatronKit/WorkerProtocol.swift),
runs audio-separator one step after the other, and prints one JSON event per
line on stdout. Library logs go to stderr, so stdout carries only events.

    {"event": "step", "index": 0, "count": 4, "model": "..."}
    {"event": "downloading", "model": "..."}
    {"event": "progress", "fraction": 0.42}
    {"event": "stem", "kind": "vocals", "path": "/.../stems/vocals.flac"}
    {"event": "done", "seconds": 123.4}
    {"event": "error", "message": "..."}
"""
import json
import logging
import os
import re
import shutil
import sys
import time

# Keep the real stdout for events, and send everything else to stderr.
EVENTS = os.fdopen(os.dup(1), "w", buffering=1)
os.dup2(2, 1)
sys.stdout = sys.stderr

STEM_NAME = re.compile(r"_\(([^)]+)\)")


def emit(**fields):
    EVENTS.write(json.dumps(fields, ensure_ascii=False) + "\n")
    EVENTS.flush()


def report_progress():
    """Turns audio-separator's tqdm bars into progress events, at most 4 a second."""
    try:
        import tqdm
    except ImportError:
        return
    original = tqdm.tqdm.update
    last = [0.0]

    def update(self, n=1):
        result = original(self, n)
        if self.total:
            fraction = min(self.n / self.total, 1.0)
            now = time.monotonic()
            if now - last[0] > 0.25 or fraction >= 1:
                last[0] = now
                emit(event="progress", fraction=round(fraction, 4))
        return result

    tqdm.tqdm.update = update


def stem_kind(path, stems):
    """The track kind for an output file, from the '(Stem)' part of its name."""
    for name in reversed(STEM_NAME.findall(os.path.basename(path))):
        kind = stems.get(name.lower())
        if kind:
            return kind
    return None


def run(job):
    started = time.monotonic()
    report_progress()
    from audio_separator.separator import Separator

    work, stems_dir, model_dir = job["workDir"], job["stemsDir"], job["modelDir"]
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work)
    os.makedirs(stems_dir, exist_ok=True)
    os.makedirs(model_dir, exist_ok=True)

    tracks = {}
    steps = job["steps"]
    for index, step in enumerate(steps):
        emit(event="step", index=index, count=len(steps), model=step["model"])
        source = job["input"] if step.get("input") is None else tracks[step["input"]]
        out = os.path.join(work, f"step{index}")
        os.makedirs(out)
        if not os.path.exists(os.path.join(model_dir, step["model"])):
            emit(event="downloading", model=step["model"])
        separator = Separator(
            log_level=logging.WARNING,
            model_file_dir=model_dir,
            output_dir=out,
            output_format="FLAC",
            # Scale a track down only if it would clip, so the tracks keep
            # their balance and still add up to the mix.
            normalization_threshold=1.0,
        )
        separator.load_model(model_filename=step["model"])
        for written in separator.separate(source):
            path = written if os.path.isabs(written) else os.path.join(out, written)
            kind = stem_kind(path, step["stems"])
            if kind:
                target = os.path.join(work, f"{kind}.flac")
                shutil.move(path, target)
                tracks[kind] = target

    missing = [kind for kind in job["keep"] if kind not in tracks]
    if missing:
        raise RuntimeError("Pistes manquantes : " + ", ".join(missing))
    for kind in job["keep"]:
        target = os.path.join(stems_dir, f"{kind}.flac")
        shutil.move(tracks[kind], target)
        emit(event="stem", kind=kind, path=target)
    shutil.rmtree(work, ignore_errors=True)
    emit(event="done", seconds=round(time.monotonic() - started, 2))


def main():
    try:
        run(json.load(sys.stdin))
    except Exception as error:  # Reported to the app, which shows it.
        logging.exception("separation failed")
        emit(event="error", message=str(error) or type(error).__name__)
        sys.exit(1)


if __name__ == "__main__":
    main()
