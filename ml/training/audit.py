"""Audit the original split and fit screening policy without updating model weights."""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path

import torch
from PIL import Image
from ml.screening import quality, class_info, rgb
from torch.nn import functional as F
from torch.utils.data import DataLoader

from ml.model import load
from ml.training.prepare import LABELS
from ml.training.run import Leaves, report


@torch.inference_mode()
def collect(net, rows, root, size, device):
    vectors, targets = [], []
    for x, y in DataLoader(Leaves(root, rows, size, False), batch_size=48):
        x = x.to(device, memory_format=torch.channels_last)
        vectors.append(net.avgpool(net.features(x)).flatten(1).cpu())
        targets.append(y)
    features = torch.cat(vectors)
    return net.classifier(features.to(device)).cpu(), F.normalize(features), torch.cat(targets)


def calibration(logits, truth, temperature):
    scaled = logits / temperature
    confidence, prediction = scaled.softmax(1).max(1)
    correct = prediction == truth
    ece = 0.
    for i in range(10):
        group = (confidence > i / 10) & (confidence <= (i + 1) / 10)
        ece += (confidence[group] - correct[group].float()).sum().abs().item() / len(truth)
    return dict(nll=F.cross_entropy(scaled, truth).item(), ece=ece)


def fit(train, validation, labels):
    _, vectors, targets = train
    centers = F.normalize(torch.stack([vectors[targets == i].mean(0) for i in range(len(labels))]))
    centers = centers.round(decimals=6)
    logits, features, truth = validation
    grid = [i / 100 for i in range(20, 301)]
    temperature = min(grid, key=lambda t: F.cross_entropy(logits / t, truth).item())
    confidence, prediction = (logits / temperature).softmax(1).max(1)
    correct = prediction == truth
    similarities = (features * centers[prediction]).sum(1)
    # Per-class cutoffs keep small classes from being swamped by common ones.
    floors = []
    for i in range(len(labels)):
        good = correct & (truth == i)
        if good.sum() < 10:
            raise ValueError("Insufficient validation support for " + labels[i])
        floors.append(dict(similarity=torch.quantile(similarities[good], .02).item(),
                           probability=torch.quantile(confidence[good], .05).item()))
    return dict(temperature=temperature, floors=floors, centers=centers.tolist())


def selective(rows, root, labels, pred, accepted):
    """Simulate an accurate crop declaration on test photos only."""
    counts = Counter()
    for (path, y), prediction, passes in zip(rows, pred.tolist(), accepted.tolist()):
        with Image.open(root / path) as photo:
            issue = quality(rgb(photo))
        if issue:
            counts[issue] += 1
        elif class_info(labels[y])[0] != class_info(labels[prediction])[0]:
            counts["crop_mismatch"] += 1
        elif not passes:
            counts["score_or_similarity"] += 1
        else:
            counts["accepted"] += 1
            if prediction == y:
                counts["correct"] += 1
    return counts


def gates(policy, features, logits):
    prob, pred = (logits / policy["temperature"]).softmax(1).max(1)
    similarity = (features * torch.as_tensor(policy["centers"])[pred]).sum(1)
    accepted = torch.tensor([p >= policy["floors"][i]["probability"] and
                             s >= policy["floors"][i]["similarity"]
                             for p, s, i in zip(prob.tolist(), similarity.tolist(), pred.tolist())])
    return pred, accepted


def main():
    root = Path(__file__).resolve().parents[2]
    out = root / "artifacts"
    checkpoint = out / "model.pt"
    data = root / "PlantVillage"
    manifest = json.loads((out / "manifest.json").read_text())
    device = "cuda" if torch.cuda.is_available() else "cpu"
    torch.set_num_threads(1 if device == "cuda" else 4)
    net, labels, size = load(checkpoint, device)
    net.to(memory_format=torch.channels_last)
    if labels != LABELS or labels != manifest["labels"] or labels != json.loads((out / "classes.json").read_text()):
        raise ValueError("Class mapping differs from the training manifest")
    distribution = {}
    seen = set()
    for group in ("train", "val", "test"):
        counts = Counter()
        for path, index in manifest[group]:
            if path in seen or Path(path).parent.name != labels[index]:
                raise ValueError("Split overlap or folder mismatch")
            seen.add(path)
            counts[labels[index]] += 1
        distribution[group] = counts
    def split(key):
        print("Evaluating", key, device, flush=True)
        return collect(net, manifest[key], data, size, device)
    policy = fit(split("train"), split("val"), labels)
    digest = sha256(checkpoint.read_bytes()).hexdigest()
    policy.update(sha256=digest, labels=labels, size=size, revision=1)
    logits, features, truth = split("test")
    pred, accepted = gates(policy, features, logits)
    outcomes = selective(manifest["test"], data, labels, pred, accepted)
    result = report(truth.tolist(), pred.tolist(), labels)
    errors = Counter((labels[y], labels[p]) for y, p in zip(truth.tolist(), pred.tolist()) if y != p)
    result.update(selective_known_crop=outcomes, dataset=manifest["stats"], version=digest, distribution=distribution, image_size=size, temperature=policy["temperature"],
                  class_to_idx={label:i for i,label in enumerate(labels)}, top_errors=errors.most_common(10),
                  before=calibration(logits, truth, 1), after=calibration(logits, truth, policy["temperature"]),
                  score_and_similarity_pass=int(accepted.sum()),
                  correct_among_passing=int((accepted & (pred == truth)).sum()))
    (root / "ml/evaluation.json").write_text(json.dumps(result, indent=2) + "\n")
    (root / "ml/calibration.json").write_text(json.dumps(policy, separators=(",", ":"))+"\n")
    print(result["accuracy"], result["macro"], result["before"], result["after"])


if __name__ == "__main__":
    main()
