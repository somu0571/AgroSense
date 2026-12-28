"""Selective classification for the original PlantVillage checkpoint."""
from hashlib import sha256
import json
from pathlib import Path

import torch
from torch.nn import functional as F
from torchvision.transforms.functional import pil_to_tensor

from ml.model import rgb, transform

CROPS = {"Pepper": "Bell pepper", "Tomato": "Tomato", "Potato": "Potato"}
ALIASES = {"tomato": "Tomato", "टमाटर": "Tomato", "potato": "Potato", "आलू": "Potato",
           "bell pepper": "Bell pepper", "capsicum": "Bell pepper", "शिमला मिर्च": "Bell pepper"}


def policy_for(path, model, policy_path=None):
    digest = sha256(path.read_bytes()).hexdigest()
    source = policy_path or Path(__file__).with_name("calibration.json")
    if not source.is_file():
        return digest, None
    config = json.loads(source.read_text())
    if digest != config["sha256"]:
        return digest, None
    net, labels, size = model
    centers = torch.tensor(config["centers"])
    if (labels != config["labels"] or size != config["size"] or
            centers.shape != (len(labels), net.classifier[1].in_features) or
            len(config["floors"]) != len(labels) or config["temperature"] <= 0):
        raise ValueError("Calibration and checkpoint are incompatible.")
    config["centers"] = centers
    return digest, config


def quality(image):
    """Conservative photographic heuristics. They cannot verify a species."""
    if min(image.size) < 128:
        return "resolution"
    red, green, blue = pil_to_tensor(image.resize((192, 192))).float()
    gray = (red * .299 + green * .587 + blue * .114)
    if gray.mean() < 25:
        return "dark"
    if gray.mean() > 241:
        return "exposure"
    lap = (4 * gray[1:-1, 1:-1] - gray[2:, 1:-1] - gray[:-2, 1:-1]
           - gray[1:-1, 2:] - gray[1:-1, :-2])
    if lap.var() < 12:
        return "blur"
    vegetation = (green > 1.04 * red) & (green > 1.08 * blue) & (green > 35)
    if vegetation.float().mean() < .015:
        return "no_foliage"
    return None


def class_info(label):
    prefix, suffix = label.split("_", 1)
    disease = suffix.lstrip("_").removeprefix("bell___").replace("YellowLeaf", "Yellow leaf")
    return CROPS[prefix], " ".join(disease.replace("_", " ").split())


@torch.inference_mode()
def screen(model, policy, image, crop=None, diagnostics=False):
    digest, config = policy
    result = dict(modelVersion="efficientnet-b0-" + digest[:16], status="inconclusive",
                  policyVersion=config["revision"] if config else None,
                  label=None, confidence=None, crop=None)
    declared = (crop or "").strip().casefold()
    expected = ALIASES.get(declared)
    if declared and declared not in ("unknown", "unsure") and not expected:
        return dict(result, status="unsupported_crop",
                    reason="rice" if declared in ("rice", "paddy", "धान", "चावल") else "unsupported")
    image = rgb(image)
    problem = quality(image)
    if problem:
        return dict(result, status="non_plant" if problem == "no_foliage" else "unusable",
                    reason=problem)
    if not config:
        return dict(result, reason="uncalibrated")
    net, labels, size = model
    x = transform(size)(image).unsqueeze(0)
    features = net.avgpool(net.features(x)).flatten(1)
    scores = (net.classifier(features) / config["temperature"]).softmax(1)[0]
    top = scores.topk(3).indices.tolist()
    if diagnostics:
        result["candidates"] = [
            dict(label=labels[i], crop=class_info(labels[i])[0], disease=class_info(labels[i])[1],
                 confidence=float(scores[i]), supported=True) for i in top
        ]
    if not expected:
        return dict(result, reason="confirm_crop")
    best = top[0]
    if class_info(labels[best])[0] != expected:
        return dict(result, reason="crop_mismatch")
    similarity = float(F.cosine_similarity(features, config["centers"][best].unsqueeze(0)))
    floor = config["floors"][best]
    if similarity < floor["similarity"]:
        return dict(result, reason="atypical")
    if float(scores[best]) < floor["probability"]:
        return dict(result, status="uncertain_disease", reason="ambiguous", crop=expected)
    return dict(result, status="supported", label=labels[best], crop=expected, confidence=float(scores[best]))
