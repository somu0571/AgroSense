import hmac
import io
import os
import logging
from contextlib import asynccontextmanager
from pathlib import Path
from threading import Lock

from dotenv import load_dotenv
from fastapi import FastAPI, Form, Header, HTTPException, UploadFile
from PIL import Image
import torch

from ml.model import load
from ml.screening import screen, policy_for

ROOT = Path(__file__).resolve().parents[1]
load_dotenv(ROOT / ".env")
inference = Lock()


def upload_limit():
    value = os.getenv("MAX_UPLOAD_SIZE_MB", "6")
    if not value.isdigit() or not 1 <= int(value) <= 16:
        raise RuntimeError("MAX_UPLOAD_SIZE_MB must be 1–16")
    return int(value) * 1024 * 1024



@asynccontextmanager
async def lifespan(app):
    torch.set_num_threads(min(4, torch.get_num_threads()))
    production = os.getenv("NODE_ENV") == "production"
    if production and not os.getenv("ML_SERVICE_TOKEN", "").strip():
        raise RuntimeError("Set ML_SERVICE_TOKEN on Express and FastAPI.")
    path = ROOT / (os.getenv("MODEL_PATH") or "artifacts/model.pt")
    if not path.is_file():
        if production:
            raise RuntimeError("MODEL_PATH must point to a trained checkpoint.")
        logging.warning("Check MODEL_PATH. Prediction is disabled until restart.")
    app.state.model = load(path) if path.is_file() else None
    app.state.limit = upload_limit()
    if app.state.model:
        app.state.policy = policy_for(path, app.state.model)
        if app.state.policy[1] is None:
            if production:
                raise RuntimeError("Run python -m ml.training.audit for this checkpoint.")
            logging.warning("Calibration missing or stale. Disease results disabled.")
    yield


app = FastAPI(title="AgroSense leaf classifier", lifespan=lifespan)


@app.get("/health")
def health():
    return {"ready": app.state.model is not None,
            "calibrated": app.state.model is not None and app.state.policy[1] is not None}


@app.post("/predict")
def classify(image: UploadFile, authorization: str = Header(default=""),
             crop: str = Form(default="", max_length=80)):
    token = os.getenv("ML_SERVICE_TOKEN")
    if token and not hmac.compare_digest(authorization.encode(), f"Bearer {token}".encode()):
        raise HTTPException(401, "Unauthorized")
    if app.state.model is None:
        raise HTTPException(503, "Model unavailable. Train or configure MODEL_PATH and restart.")
    raw = image.file.read(app.state.limit + 1)
    if len(raw) > app.state.limit:
        raise HTTPException(413, "Upload exceeds configured size")
    try:
        with Image.open(io.BytesIO(raw), formats=["JPEG", "PNG", "WEBP"]) as img:
            if image.content_type != Image.MIME.get(img.format) or getattr(img, "is_animated", False):
                raise HTTPException(422, "Invalid image type")
            if img.width * img.height > 16_000_000:
                raise HTTPException(422, "Unsupported image dimensions")
            with inference:
                img.load()
                return screen(app.state.model, app.state.policy, img, crop,
                              os.getenv("NODE_ENV", "development") == "development")
    except (OSError, ValueError, Image.DecompressionBombError) as exc:
        raise HTTPException(422, "Invalid image. Choose a JPEG, PNG or WebP.") from exc
