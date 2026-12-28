"""Check the shipped policy without fitting on field or held-out images."""
from collections import Counter
import json
from pathlib import Path
from unittest.mock import patch

from PIL import Image, ImageEnhance
import torch

from ml.model import load
from ml.screening import policy_for, screen, class_info
from ml.training.audit import collect, calibration, gates, selective

# PlantDoc test folder names to PlantVillage indices. Omit ambiguous virus labels.
CLASSES = {"Potato leaf early blight": 2, "Potato leaf late blight": 3,
           "Tomato leaf bacterial spot": 5, "Tomato Early blight leaf": 6,
           "Tomato leaf late blight": 7, "Tomato mold leaf": 8,
           "Tomato Septoria leaf spot": 9, "Tomato leaf": 14, "Bell_pepper leaf": 1}


def check(samples, model, policy, brightness=1.):
    counts = Counter()
    for path, label in samples:
        with Image.open(path) as img:
            if brightness != 1:
                img = ImageEnhance.Brightness(img.convert("RGB")).enhance(brightness)
            result = screen(model, policy, img, class_info(label)[0])
        counts[result.get("reason", "accepted")] += 1
        if result.get("label") == label:
            counts["correct"] += 1
    return counts


def main():
    root = Path(__file__).resolve().parents[2]
    out = root / "artifacts"
    manifest = json.loads((out / "manifest.json").read_text())
    path = out / "model.pt"
    torch.set_num_threads(2)
    model = load(path)
    policy = policy_for(path, model)
    net, labels, size = model
    assert labels == manifest["labels"] and not net.training
    config = policy[1]
    photos = [(p, labels[CLASSES[p.parent.name]]) for p in sorted((out/"plantdoc").glob("*/*.jpg"))
              if p.parent.name in CLASSES]
    if photos:
        with patch("ml.screening.framing", lambda im: (im, [])):
            print("PlantDoc original", len(photos), check(photos, model, (policy[0], {k:v for k,v in config.items() if k!="direction"})))
        print("PlantDoc framed", len(photos), check(photos, model, policy))
    data = root / "PlantVillage"
    samples = [(data/p, labels[y]) for p, y in manifest["test"][::25]]
    for factor in (.5, 1., 1.5):
        print("Lighting", factor, len(samples), check(samples, model, policy, factor))
    for photo in (out/"independent").glob("*.jpg"):
        with Image.open(photo) as image:
            print(photo.stem, screen(model, policy, image, "Tomato" if photo.stem=="object" else photo.stem))
    device = "cuda" if torch.cuda.is_available() else "cpu"
    net.to(device=device, memory_format=torch.channels_last)
    for split in ("val", "test"):
        rows = manifest[split]
        logits, features, truth = collect(net, rows, data, size, device)
        pred, accepted = gates(config, features, logits)
        if "direction" in config:
            accepted &= ((features - config["centers"][pred]) @ config["direction"]) <= config["limit"]
        print(split, len(rows), int((pred == truth).sum()), calibration(logits, truth, config["temperature"]),
              selective(rows, data, labels, pred, accepted))


if __name__ == "__main__":
    main()
