#!/usr/bin/env python3
"""Generate <video>_depth.mp4 SBS depth companions for the Godot VR player.

Output contract (vr_sbs.gdshader / player.gd):
- <source stem>_depth.mp4 beside the source; no audio; source timestamps.
- Side-by-side: left half = first colour view, right half = second
  (mono sources repeat one map). Each half covers exactly the colour view
  after alpha packing is removed, in the same projection.
- H.264 yuv420p with the source frame rate, timestamps, geometry and colour metadata.
  Y=235 (white) is near, Y=16 (black) is far, linear between --near/--far.
"""
import argparse
import inspect
import sys
import time
from fractions import Fraction
from pathlib import Path

import av
import numpy as np
import torch
import torch.nn.functional as F
from huggingface_hub import hf_hub_download, list_repo_files
from transformers import AutoConfig, AutoImageProcessor, AutoModel, AutoModelForDepthEstimation

DEFAULT_MODEL = "depth-anything/Depth-Anything-V2-Metric-Indoor-Base-hf"
VIDEO_EXTENSIONS = {".mp4", ".mov", ".m4v"}
SKIP_SUFFIXES = ("_depth", "_xalpha", "_preview", "_p")

def detect_layout(stem: str, stereo: str) -> tuple[str, str]:
    """Mirror player.gd _configure_filename_video_mode()."""
    name = stem.lower()
    if stereo == "auto":
        if "sbs" in name or "_lr" in name or "lr_180" in name:
            stereo = "sbs"
        elif any(t in name for t in ("over_under", "overunder", "_ou", "_tb")):
            stereo = "tb"
        elif "mono" in name or "_2d" in name:
            stereo = "mono"
        else:
            stereo = "sbs"
    if "_alpha_right" in name:
        packing = "alpha_right"
    elif "_alpha_below" in name:
        packing = "alpha_below"
    else:
        packing = "none"
    return stereo, packing

def eye_boxes(width: int, height: int, stereo: str, packing: str):
    """(x, y, w, h) of colour view 0 and 1, matching the shader's sampling."""
    cw, ch = width, height
    if packing == "alpha_right":
        cw //= 2
    elif packing == "alpha_below":
        ch //= 2
    if stereo == "sbs":
        return [(0, 0, cw // 2, ch), (cw // 2, 0, cw // 2, ch)]
    if stereo == "tb":
        return [(0, 0, cw, ch // 2), (0, ch // 2, cw, ch // 2)]
    return [(0, 0, cw, ch), (0, 0, cw, ch)]

class DepthModel:
    def __init__(self, model_id: str, device: str):
        self.device = device
        self.dtype = torch.float32
        checkpoint = resolve_pth_checkpoint(model_id)
        if checkpoint is None:
            self.processor = AutoImageProcessor.from_pretrained(model_id, trust_remote_code=True)
            self.model = AutoModelForDepthEstimation.from_pretrained(model_id, trust_remote_code=True)
        else:
            wrapper_dir = Path(__file__).resolve().parent
            self.processor = AutoImageProcessor.from_pretrained(wrapper_dir, trust_remote_code=True)
            config = AutoConfig.from_pretrained(wrapper_dir, trust_remote_code=True)
            set_video_depth_architecture(config, checkpoint, model_id)
            self.model = AutoModel.from_config(config, trust_remote_code=True)
            state_dict = torch.load(checkpoint, map_location="cpu", weights_only=True)
            for key in ("state_dict", "model"):
                if isinstance(state_dict, dict) and key in state_dict:
                    state_dict = state_dict[key]
            state_dict = {key.removeprefix("module."): value for key, value in state_dict.items()}
            self.model.load_state_dict(state_dict)
        self.is_video = "videos" in inspect.signature(self.processor.preprocess).parameters
        self.model.to(device).eval()

    @torch.inference_mode()
    def __call__(self, images, size):
        pixels = self.processor(images=images, return_tensors="pt")["pixel_values"]
        with torch.autocast(device_type=self.device, dtype=torch.float16, enabled=self.device == "cuda"):
            depth = self.model(pixel_values=pixels.to(self.device, self.dtype)).predicted_depth.float()
        if depth.ndim == 4:
            # Temporal model batches are (eye, frame); the encoder needs (frame, eye).
            depth = depth.transpose(0, 1).flatten(0, 1)
        shrinking = size[0] <= depth.shape[-2] and size[1] <= depth.shape[-1]
        mode = "area" if shrinking else "bilinear"
        kwargs = {} if shrinking else {"align_corners": False}
        return F.interpolate(depth[:, None], size=size, mode=mode, **kwargs)[:, 0].clamp_min(1e-3)

def resolve_pth_checkpoint(model_id: str) -> Path | None:
    path = Path(model_id).expanduser()
    if path.is_file():
        if path.suffix.lower() != ".pth":
            return None
        return path
    if path.is_dir():
        checkpoints = sorted(path.glob("*.pth"))
        if len(checkpoints) == 1:
            return checkpoints[0]
        if checkpoints:
            raise ValueError(f"multiple .pth checkpoints in {path}; pass one explicitly")
        return None

    checkpoints = sorted(name for name in list_repo_files(model_id) if name.lower().endswith(".pth"))
    if len(checkpoints) == 1:
        return Path(hf_hub_download(model_id, checkpoints[0]))
    if checkpoints:
        raise ValueError(f"{model_id} contains multiple .pth checkpoints; download and pass one explicitly")
    return None

def set_video_depth_architecture(config, checkpoint: Path, model_id: str) -> None:
    name = f"{model_id} {checkpoint.name}".lower()
    if "vitl" in name or "-large" in name:
        config.encoder = "vitl"
        config.features = 256
        config.out_channels = [256, 512, 1024, 1024]
    elif "vitb" in name or "-base" in name:
        config.encoder = "vitb"
        config.features = 128
        config.out_channels = [96, 192, 384, 768]
    else:
        config.encoder = "vits"
        config.features = 64
        config.out_channels = [48, 96, 192, 384]
    config.num_frames = 32
    config.metric = "metric" in name

def to_luma(depth, near_m: float, far_m: float):
    near_weight = ((far_m - depth) / (far_m - near_m)).clamp(0, 1)
    return (16 + 219 * near_weight).round().to(torch.uint8)

def gray_frame(luma: np.ndarray, pts: int, time_base) -> av.VideoFrame:
    h, w = luma.shape
    chroma = np.full(h * w // 2, 128, np.uint8)  # U and V planes, neutral
    frame = av.VideoFrame.from_ndarray(
        np.concatenate([luma.reshape(-1), chroma]).reshape(h * 3 // 2, w), format="yuv420p")
    frame.pts = pts
    frame.time_base = time_base
    return frame

def open_encoder(writer, source_stream, width: int, height: int, crf: int):
    # codec = next((c for c in ("libx264", "hevc_nvenc", "libopenh264")
    #               if c in av.codecs_available), None)
    codec = "hevc_nvenc"

    rate = source_stream.average_rate or source_stream.guessed_rate or Fraction(30)
    stream = writer.add_stream(codec, rate=rate)
    stream.width, stream.height, stream.pix_fmt = width, height, "yuv420p"
    stream.time_base = source_stream.time_base
    if source_stream.sample_aspect_ratio is not None:
        stream.sample_aspect_ratio = source_stream.sample_aspect_ratio
    if "rotate" in source_stream.metadata:
        stream.metadata["rotate"] = source_stream.metadata["rotate"]
    ctx = stream.codec_context
    ctx.time_base = source_stream.time_base  # keep source timestamps exactly
    ctx.gop_size = max(1, round(float(rate)))  # 1 s keyframes for fast companion seeks
    source_ctx = source_stream.codec_context
    for attr in ("color_range", "colorspace", "color_primaries", "color_trc"):
        value = getattr(source_ctx, attr, None)
        if value is not None:
            try:
                setattr(ctx, attr, value)
            except (AttributeError, TypeError, ValueError):
                pass
    if codec == "libx264":
        stream.options = {"crf": str(crf), "preset": "medium"}
    elif codec == "hevc_nvenc":
        stream.options = {"rc": "vbr", "cq": str(crf)}
    return stream

def process(source: Path, args, get_model) -> bool:
    output = source.with_name(source.stem + "_depth.mp4")
    if output.exists() and not args.overwrite and output.stat().st_mtime >= source.stat().st_mtime:
        print(f"skip (up to date): {output.name}")
        return True
    stereo, packing = detect_layout(source.stem, args.stereo)

    with av.open(str(source)) as probe:
        vs = probe.streams.video[0]
        width, height = vs.codec_context.width, vs.codec_context.height
    _, _, eye_w, eye_h = eye_boxes(width, height, stereo, packing)[0]
    out_h = max(2, round(args.eye_size / 2) * 2)
    out_w = max(2, round(out_h * eye_w / eye_h / 2) * 2)
    scale = min(1.0, args.infer_size / max(eye_w, eye_h))
    work_w = max(4, round(width * scale / 4) * 4)
    work_h = max(4, round(height * scale / 4) * 4)
    boxes = eye_boxes(work_w, work_h, stereo, packing)
    expected = (2 * out_w, out_h)
    print(f"{source.name}: {stereo}/{packing}, eye {eye_w}x{eye_h} -> depth {expected[0]}x{expected[1]}")

    model = get_model()
    with av.open(str(source)) as reader, av.open(str(output), "w", format="mp4") as writer:
        vs = reader.streams.video[0]
        vs.thread_type = "AUTO"
        encoder = open_encoder(writer, vs, *expected, args.crf)
        batch, count, started = [], 0, time.time()

        def flush():
            per = 1 if stereo == "mono" else 2
            if model.is_video:
                images = [[eyes[eye] for _, eyes in batch] for eye in range(per)]
            else:
                images = [eye for _, eyes in batch for eye in eyes[:per]]
            depth = model(images, (out_h, out_w))
            for i, (pts, _) in enumerate(batch):
                left, right = depth[i * per], depth[i * per + per - 1]
                luma = torch.cat([to_luma(left, args.near, args.far),
                                  to_luma(right, args.near, args.far)], dim=1)
                for packet in encoder.encode(gray_frame(luma.cpu().numpy(), pts, vs.time_base)):
                    writer.mux(packet)
            batch.clear()

        for frame in reader.decode(vs):
            rgb = frame.reformat(width=work_w, height=work_h, format="rgb24",
                                 interpolation="AREA").to_ndarray()
            batch.append((frame.pts, [rgb[y:y + h, x:x + w] for x, y, w, h in boxes]))
            count += 1
            if len(batch) >= args.batch:
                flush()
            if count % 300 == 0:
                print(f"  {count} frames, {count / (time.time() - started):.1f} fps", flush=True)
        if batch:
            flush()
        for packet in encoder.encode(None):
            writer.mux(packet)
    print(f"Generated {output.name}")
    return True

def iter_sources(paths):
    for raw in paths:
        path = Path(raw)
        files = sorted(p for p in path.rglob("*") if p.is_file()) if path.is_dir() else [path]
        for f in files:
            if f.suffix.lower() in VIDEO_EXTENSIONS and not f.stem.lower().endswith(SKIP_SUFFIXES):
                yield f

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="+", help="video files or folders (searched recursively)")
    ap.add_argument(
        "--model",
        default=DEFAULT_MODEL,
        help="HF depth model/repo, local model folder, or .pth checkpoint",
    )
    ap.add_argument("--stereo", choices=("auto", "sbs", "tb", "mono"), default="sbs")
    ap.add_argument("--eye-size", type=int, default=512, help="depth height per eye (px)")
    ap.add_argument("--infer-size", type=int, default=1024, help="model input long side per eye")
    ap.add_argument("--near", type=float, default=0, help="metres mapped to white (2 m in player)") # i think the help is not correct
    ap.add_argument("--far", type=float, default=10, help="metres mapped to black (5 m in player)") # i think the help is not correct
    ap.add_argument("--batch", type=int, default=8, help="frames per GPU batch")
    ap.add_argument("--crf", type=int, default=20)
    ap.add_argument("--overwrite", action="store_true")
    args = ap.parse_args()
    if args.near >= args.far:
        ap.error("need --near < --far")

    device = "cuda" if torch.cuda.is_available() else "cpu"
    if device == "cpu":
        print("warning: CUDA unavailable, running on CPU (slow)", file=sys.stderr)
    model = None

    def get_model():
        nonlocal model
        if model is None:
            model = DepthModel(args.model, device)
        return model

    failed = 0
    for source in iter_sources(args.paths):
        try:
            failed += not process(source, args, get_model)
        except KeyboardInterrupt:
            raise
        except Exception as exc:  # keep batch runs going
            failed += 1
            print(f"ERROR {source}: {exc}", file=sys.stderr)
    sys.exit(1 if failed else 0)

if __name__ == "__main__":
    main()