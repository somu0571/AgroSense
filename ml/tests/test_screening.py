import json
from pathlib import Path

from fastapi.testclient import TestClient
from PIL import Image, ImageFilter, ImageEnhance
import pytest
import torch

from ml.api import app
from ml.model import load
from ml.screening import policy_for, screen, class_info, quality, framing, rgb
from ml.training.prepare import LABELS

path = Path("artifacts/model.pt")
photos = Path("artifacts/independent")


@pytest.fixture(scope="module")
def classifier():
    if not path.exists():
        pytest.skip("local checkpoint needed")
    torch.set_num_threads(3)
    model = load(path)
    policy = policy_for(path, model)
    assert policy[1] is not None
    return model, policy


def test_quality_and_no_foliage():
    assert quality(Image.new("RGB", (200, 200))) == "dark"
    assert quality(Image.new("RGB", (64, 64))) == "resolution"
    assert quality(Image.new("RGB", (256, 256), "white")) == "exposure"
    stripes = Image.new("RGB", (192, 192), "blue")
    for i in range(0, 192, 6):
        stripes.paste("red", (i, 0, i + 2, 192))
    assert quality(stripes) == "no_foliage"


def test_framing_and_exif():
    image = Image.new("RGB", (560, 200), "#ececea")
    image.paste("green", (375, 24, 555, 176))
    square, hints = framing(image)
    assert square.size == (200, 200)
    assert square.getpixel((100, 100)) == (0, 128, 0)
    assert "borders" in hints
    image.getexif()[274] = 6
    assert rgb(image).size == (200, 560)


def test_uncertain_matches_are_crop_specific_and_logged(classifier, caplog):
    if not Path("artifacts/manifest.json").exists():
        pytest.skip("local manifest needed")
    model, (digest, config) = classifier
    sample = Path("PlantVillage") / json.loads(Path("artifacts/manifest.json").read_text())["test"][0][0]
    # Exercise the uncertainty branch with a deliberately strict test policy.
    strict = {**config, "floors": [{**v, "probability": 1.1} for v in config["floors"]]}
    with Image.open(sample) as img:
        result = screen(model, (digest, strict), img, "Bell pepper")
        assert result["status"] == "uncertain_disease"
        assert result["label"] is result["confidence"] is None
        assert 0 < len(result["candidates"]) <= 3
        assert all(r["crop"] == "Bell pepper" for r in result["candidates"])
        assert "topFive" not in caplog.text
        with caplog.at_level("INFO", logger="uvicorn.error"):
            screen(model, (digest, config), img, "Bell pepper", diagnostics=True)
        assert "topFive" in caplog.text and "logits" in caplog.text


def test_evaluation_mapping():
    report = json.loads(Path("ml/evaluation.json").read_text())
    calibration = json.loads(Path("ml/calibration.json").read_text())
    assert calibration["sha256"] == report["version"]
    assert report["labels"] == calibration["labels"] == LABELS
    assert set(class_info(l)[0] for l in LABELS) == {"Tomato", "Potato", "Bell pepper"}
    assert report["temperature"] == calibration["temperature"]
    assert all(0 < f["probability"] <= 1 and -1 <= f["similarity"] <= 1 for f in calibration["floors"])


@pytest.mark.parametrize("plant", ["Tomato", "Potato", "Bell pepper"])
def test_held_out(classifier, plant):
    if not Path("PlantVillage").exists():
        pytest.skip("local split needed")
    rows = json.loads(Path("artifacts/manifest.json").read_text())["test"]
    samples = [(f, LABELS[i]) for f, i in rows if class_info(LABELS[i])[0] == plant][:10]
    correct = 0
    for filename, label in samples:
        with Image.open(Path("PlantVillage") / filename) as img:
            result = screen(*classifier, img, plant, True)
            if result["label"]:
                assert result["crop"] == plant
                assert result["label"] == result["candidates"][0]["label"]
                assert len(result["candidates"]) == 3
                correct += int(result["label"] == label)
            else:
                assert result["confidence"] is None
    assert correct >= 5


@pytest.mark.parametrize("name", ["tomato", "potato", "rice", "corn", "object"])
def test_independent(classifier, name):
    file = photos / (name + ".jpg")
    if not file.exists():
        pytest.skip("independent photo needed")
    with Image.open(file) as image:
        assert screen(*classifier, image)["label"] is None
        crop = name if name != "object" else "Tomato"
        result = screen(*classifier, image, crop)
        if name == "rice":
            assert screen(*classifier, image, "Tomato")["label"] is None
        if name in ("rice", "corn"):
            assert result["status"] == "unsupported_crop"
        if name in ("rice", "corn", "object"):
            assert result["label"] is None
        else:
            assert not result["label"] or result["crop"].lower() == name
        if name == "tomato":
            for img in [image.filter(ImageFilter.GaussianBlur(12)), ImageEnhance.Brightness(image).enhance(.04)]:
                assert screen(*classifier, img, crop)["status"] == "unusable"


def test_request_contract(classifier, monkeypatch):
    monkeypatch.setenv("ML_SERVICE_TOKEN", "test")
    monkeypatch.setenv("NODE_ENV", "production")
    headers = {"Authorization": "Bearer test"}
    if not Path("PlantVillage").exists():
        pytest.skip("original test split needed")
    sample = Path("PlantVillage") / json.loads(Path("artifacts/manifest.json").read_text())["test"][0][0]
    files = {"image": ("photo.jpg", sample.read_bytes(), "image/jpeg")}
    with TestClient(app, headers=headers) as client:
        supported = client.post("/predict", files=files, data={"crop": "Bell pepper"}).json()
        assert "candidates" not in supported
        assert supported["status"] == "supported"
        assert client.post("/predict", files=files).json()["label"] is None
        assert client.post("/predict", files=files, data={"crop": "धान"}).json()["reason"] == "rice"
        assert client.post("/predict", files={"image": ("fake.png", sample.read_bytes(), "image/png")}).status_code == 422
        assert client.post("/predict", files={"image": ("big.jpg", b"x" * (app.state.limit + 1), "image/jpeg")}).status_code == 413
