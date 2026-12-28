"""Selective classification for the original PlantVillage checkpoint."""
from hashlib import sha256
import json
import logging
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
    domain_file = source.with_name("domain.json")
    if domain_file.is_file():
        domain = json.loads(domain_file.read_text())
        if domain["sha256"] == digest:
            config["direction"] = torch.tensor(domain["direction"])
            config["limit"] = domain["limit"]
            config["revision"] = domain["revision"]
    return digest, config


def framing(image):
    """Use the green area to center the largest square without stretching a leaf."""
    w, h = image.size
    sample = pil_to_tensor(image.resize((96, 96))).float()
    r, g, b = sample
    mask = (g > 1.04 * r) & (g > 1.08 * b) & (g > 35)
    warnings = []
    if mask.float().mean() < .12:
        warnings.append("background")
    # Wide uniform header/footer bands can be screenshot chrome or letterboxing.
    if any(float(t.std(dim=(1, 2)).max()) < 3 for t in
           (sample[:, :6], sample[:, -6:])) and float(sample.std()) > 20:
        warnings.append("borders")
    if w == h:
        return image, warnings
    y, x = torch.where(mask)
    edge = min(w, h)
    def offset(indices, length):
        center = (float(indices.float().median()) + .5) / 96 if indices.numel() else .5
        return min(length - edge, max(0, round(center * length - edge / 2)))
    left, top = offset(x, w), offset(y, h)
    return image.crop((left, top, left + edge, top + edge)), warnings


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
    trace = dict(original=image.size, input=model[2], channels="RGB", normalization="ImageNet",
                 temperature=config["temperature"] if config else None)
    def finish(**outcome):
        response = {**result, **outcome}
        if diagnostics:
            logging.getLogger("uvicorn.error").info(
                "Leaf screening %s", {**trace, "status": response["status"],
                                       "reason": response.get("reason"), "confidence": response["confidence"]})
        return response

    declared = (crop or "").strip().casefold()
    expected = ALIASES.get(declared)
    if declared and declared not in ("unknown", "unsure") and not expected:
        return finish(status="unsupported_crop",
                      reason="rice" if declared in ("rice", "paddy", "धान", "चावल") else "unsupported")
    image, warnings = framing(rgb(image))
    trace.update(framed=image.size, warnings=warnings)
    result["qualityHints"] = warnings
    problem = quality(image)
    if problem:
        return finish(status="non_plant" if problem == "no_foliage" else "unusable", reason=problem)
    if not config:
        return finish(reason="uncalibrated")
    net, labels, size = model
    x = transform(size)(image).unsqueeze(0)
    features = net.avgpool(net.features(x)).flatten(1)
    logits = net.classifier(features)[0]
    scores = (logits / config["temperature"]).softmax(0)
    top = scores.topk(5).indices.tolist()
    best = top[0]
    def candidate(i):
        crop_name, disease = class_info(labels[i])
        return dict(label=labels[i], crop=crop_name, disease=disease,
                    confidence=float(scores[i]), supported=True)
    if diagnostics:
        trace.update(logits=logits.tolist(), topFive=[candidate(i) for i in top])
    if not expected:
        return finish(reason="confirm_crop")
    if class_info(labels[best])[0] != expected:
        return finish(reason="crop_mismatch")
    similarity = float(F.cosine_similarity(features, config["centers"][best].unsqueeze(0)))
    floor = config["floors"][best]
    trace.update(similarity=similarity, floor=floor)
    if similarity < floor["similarity"]:
        return finish(reason="atypical")
    unfamiliar = False
    if "direction" in config:
        distance = float((F.normalize(features)[0] - config["centers"][best]) @ config["direction"])
        trace.update(sceneDistance=distance, sceneLimit=config["limit"])
        unfamiliar = distance > config["limit"]
    if unfamiliar and "background" not in warnings:
        warnings.append("background")
    if unfamiliar or float(scores[best]) < floor["probability"]:
        candidates = [candidate(i) for i in top[:3] if class_info(labels[i])[0] == expected]
        return finish(status="uncertain_disease", reason="ambiguous", crop=expected,
                      candidates=candidates)
    if diagnostics:
        result["candidates"] = [candidate(i) for i in top[:3]]
    return finish(status="supported", label=labels[best], crop=expected, confidence=float(scores[best]))
