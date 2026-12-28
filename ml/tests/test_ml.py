import io
import json
from pathlib import Path

from fastapi.testclient import TestClient
from PIL import Image
import pytest
import torch

from ml.api import app
from ml.model import build, load, predict, transform
from ml.training.prepare import LABELS, prepare
from ml.training.run import report


def test_every_disease_class_has_one_sourced_guide_entry():
    guide = json.loads(Path("mobile/assets/guide.json").read_text(encoding="utf8"))
    assert sorted(label for entry in guide for label in entry["labels"]) == [
        label for label in LABELS if not label.endswith("healthy")
    ]
    for entry in guide:
        assert entry["source"].startswith("https://")
        assert all(entry["hi"][key].strip() for key in ("name", "symptoms", "care", "prevention", "cause"))
        assert all(entry[key].strip() for key in ("symptoms", "care", "prevention", "cause"))


def test_split_is_deterministic_and_disjoint(tmp_path):
    for label in ["a", "b"]:
        folder = tmp_path / label
        folder.mkdir()
        for n in range(12):
            Image.new("RGB", (48, 48), (n, ord(label), 7)).save(folder / f"{n}.png")
    for other in ["a", "b"]:
        (tmp_path / other / "repeat.png").write_bytes((tmp_path / "a/0.png").read_bytes())
    (tmp_path / "b/bad.jpg").write_bytes(b"x")
    result = prepare(tmp_path, labels=["a", "b"])
    assert result == prepare(tmp_path, labels=["a", "b"])
    assert result["stats"]["conflicting_groups"] == 1
    assert result["stats"]["duplicates"] == 2
    assert len(result["stats"]["invalid"]) == 1
    hashes = set()
    for name in ["train", "val", "test"]:
        for path, _ in result[name]:
            pixels = (tmp_path / path).read_bytes()
            assert pixels not in hashes
            hashes.add(pixels)
    assert len(hashes) == 23


def test_transform_and_metrics():
    img = Image.new("RGB", (53, 70), "green")
    t = transform(64)
    assert t(img).shape == (3, 64, 64)
    assert torch.equal(t(img), t(img))
    assert transform(64, True)(img).isfinite().all()
    stats = report([0, 1, 1], [0, 0, 1], ["a", "b"])
    assert stats["confusion_matrix"] == [[1, 0], [1, 1]]
    assert stats["accuracy"] == pytest.approx(2/3)


def test_endpoint_and_checkpoint(tmp_path, monkeypatch):
    file = tmp_path / "test.pt"
    monkeypatch.setenv("MODEL_PATH", str(file))
    monkeypatch.setenv("ML_SERVICE_TOKEN", "secret")
    data = io.BytesIO()
    image = Image.new("RGB", (50, 50), "green")
    image.save(data, "JPEG")
    files = {"image": ("image.jpg", data.getvalue(), "image/jpeg")}
    headers = {"Authorization": "Bearer secret"}
    with TestClient(app) as client:
        assert client.post("/predict", files=files).status_code == 401
        assert client.post("/predict", files=files, headers=headers).status_code == 503
    torch.save(dict(state=build(2).state_dict(), labels=["a", "b"], size=64), file)
    with TestClient(app) as client:
        assert client.get("/health").json()["ready"]
        assert client.post("/predict", files={"image": b"bad"}, headers=headers).status_code == 422
        result = client.post("/predict", files=files, headers=headers).json()
        assert result["label"] is None and result["status"] == "unusable"
        assert result["reason"] == "resolution"
        assert predict(load(file), image)["label"] in ("a", "b")


@pytest.mark.skipif(
    not all(Path(p).exists() for p in ("artifacts/model.pt", "artifacts/manifest.json", "PlantVillage")),
    reason="Local checkpoint, original images and split manifest required",
)
def test_local_model():
    doc = json.loads(Path("artifacts/manifest.json").read_text())
    with Image.open(Path("PlantVillage") / doc["test"][0][0]) as sample:
        assert predict(load(Path("artifacts/model.pt")), sample)["label"] in doc["labels"]


def test_production_requires_credentials_and_checkpoint(monkeypatch, tmp_path):
    monkeypatch.setenv("NODE_ENV", "production")
    monkeypatch.delenv("ML_SERVICE_TOKEN", raising=False)
    with pytest.raises(RuntimeError, match="ML_SERVICE_TOKEN"):
        with TestClient(app):
            pass
    monkeypatch.setenv("ML_SERVICE_TOKEN", "test")
    monkeypatch.setenv("MODEL_PATH", str(tmp_path / "absent.pt"))
    with pytest.raises(RuntimeError, match="MODEL_PATH"):
        with TestClient(app):
            pass
