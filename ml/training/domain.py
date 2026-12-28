"""Additional uncertainty gate for scene changes, calibrated on validation only."""
import json
from pathlib import Path
from PIL import Image
import torch
from torch.nn.functional import normalize
from ml.screening import framing, policy_for
from ml.model import load, rgb, transform
from ml.training.audit import collect


@torch.inference_mode()
def main():
    root = Path(__file__).resolve().parents[2]
    out = root / "artifacts"
    path = out / "model.pt"
    manifest = json.loads((out / "manifest.json").read_text())
    model = load(path)
    net, labels, size = model
    digest, config = policy_for(path, model)
    torch.set_num_threads(3)
    device = "cuda" if torch.cuda.is_available() else "cpu"
    net.to(device=device, memory_format=torch.channels_last)
    images = sorted((out / "field-style").glob("*/*.jpg"))
    if len(images) < 100:
        raise ValueError("Use a separate PlantDoc train reference sample")
    xs = []
    for photo in images:
        with Image.open(photo) as raw:
            xs.append(transform(size)(framing(rgb(raw))[0]))
    vectors = torch.cat([net.avgpool(net.features(b.to(device))).flatten(1).cpu()
                         for b in torch.stack(xs).split(32)])
    # Subtract the predicted class centroid to reduce class imbalance effects.
    predicted = net.classifier(vectors.to(device)).cpu().argmax(1)
    centers = config["centers"]
    direction = normalize((normalize(vectors) - centers[predicted]).mean(0), dim=0).round(decimals=7)
    for split in ("val", "test"):
        logits, features, truth = collect(net, manifest[split], root/"PlantVillage", size, device)
        pred = logits.argmax(1)
        score = (features - centers[pred]) @ direction
        if split == "val":
            limit = torch.quantile(score[pred == truth], .99).item()
            print("calibration", limit)
            (root/"ml/domain.json").write_text(json.dumps(dict(sha256=digest, direction=direction.tolist(),
                limit=limit, revision=2), separators=(",", ":"))+"\n")
        print(split, "flagged", int((score > limit).sum()), "mistakes flagged",
              int(((pred != truth) & (score > limit)).sum()))


if __name__ == "__main__":
    main()
