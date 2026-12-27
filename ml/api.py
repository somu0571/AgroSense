import hmac
import io
import os
from contextlib import asynccontextmanager
from pathlib import Path
from threading import Lock

from dotenv import load_dotenv
from fastapi import FastAPI, Header, HTTPException, UploadFile
from PIL import Image
import torch

from ml.model import load, predict

load_dotenv(Path(__file__).with_name(".env"))
inference = Lock()
LIMIT = 6 * 1024 * 1024


@asynccontextmanager
async def lifespan(app):
    torch.set_num_threads(min(4, torch.get_num_threads()))
    path = Path(os.getenv("MODEL_PATH", "artifacts/model.pt"))
    app.state.model = load(path) if path.is_file() else None
    yield


app = FastAPI(title="AgroSense leaf classifier", lifespan=lifespan)


@app.get("/health")
def health():
    return {"ready": app.state.model is not None}


@app.post("/predict")
def classify(image: UploadFile, authorization: str = Header(default="")):
    token = os.getenv("ML_SERVICE_TOKEN")
    if token and not hmac.compare_digest(authorization.encode(), f"Bearer {token}".encode()):
        raise HTTPException(401, "Unauthorized")
    if app.state.model is None:
        raise HTTPException(503, "Model unavailable. Train or configure MODEL_PATH and restart.")
    raw = image.file.read(LIMIT + 1)
    if len(raw) > LIMIT:
        raise HTTPException(413, "Maximum upload is 6 MB")
    try:
        with Image.open(io.BytesIO(raw), formats=["JPEG", "PNG", "WEBP"]) as img:
            if img.width * img.height > 16_000_000 or min(img.size) < 32:
                raise HTTPException(422, "Unsupported image dimensions")
            with inference:
                img.load()
                return predict(app.state.model, img)
    except (OSError, ValueError, Image.DecompressionBombError) as exc:
        raise HTTPException(422, "Invalid image. Choose a JPEG, PNG or WebP.") from exc
