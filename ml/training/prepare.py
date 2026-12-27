"""Build a portable, stratified manifest from the emmarex PlantVillage export."""
import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import random

from PIL import Image, ImageOps

LABELS = sorted("""
Pepper__bell___Bacterial_spot Pepper__bell___healthy
Potato___Early_blight Potato___healthy Potato___Late_blight
Tomato_Bacterial_spot Tomato_Early_blight Tomato_healthy Tomato_Late_blight
Tomato_Leaf_Mold Tomato_Septoria_leaf_spot Tomato_Spider_mites_Two_spotted_spider_mite
Tomato__Target_Spot Tomato__Tomato_mosaic_virus Tomato__Tomato_YellowLeaf__Curl_Virus
""".split())


def inspect(path):
    try:
        with Image.open(path) as source:
            rgb = ImageOps.exif_transpose(source).convert("RGB")
            digest = sha256(str(rgb.size).encode() + rgb.tobytes()).hexdigest()
            return digest, str(rgb.size)
    except (OSError, ValueError, Image.DecompressionBombError):
        return None, None


def prepare(root, seed=42, labels=LABELS):
    paths = sorted(p for p in root.rglob("*") if p.suffix.lower() in
                   {".jpg", ".jpeg", ".png"} and p.parent.name in labels)
    unique, conflicts, bad, sizes = {}, set(), [], Counter()
    with ThreadPoolExecutor(max_workers=6) as pool:
        for path, (digest, size) in zip(paths, pool.map(inspect, paths)):
            relative = path.relative_to(root).as_posix()
            if digest is None:
                bad.append(relative)
                continue
            sizes[size] += 1
            previous = unique.setdefault(digest, (path.parent.name, relative))
            if previous[0] != path.parent.name:
                conflicts.add(digest)

    groups = defaultdict(list)
    for digest, (label, path) in unique.items():
        if digest not in conflicts:
            groups[label].append(path)

    rng = random.Random(seed)
    splits = {"train": [], "val": [], "test": []}
    counts = {}
    for index, label in enumerate(labels):
        items = groups[label]
        if len(items) < 3:
            raise ValueError(f"Missing or insufficient images for {label} in {root}")
        rng.shuffle(items)
        n = max(1, round(len(items) * .15))
        for key, subset in zip(splits, (items[2*n:], items[:n], items[n:2*n])):
            splits[key].extend([item, index] for item in subset)
        counts[label] = len(items)
    stats = dict(files=len(paths), sizes=sizes, duplicates=len(paths)-len(unique)-len(bad),
                 conflicting_groups=len(conflicts), invalid=bad, usable_by_class=counts,
                 splits={k: len(v) for k, v in splits.items()})
    return dict(labels=labels, seed=seed, stats=stats, **splits)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", type=Path, default=Path("PlantVillage"))
    parser.add_argument("--out", type=Path, default=Path("artifacts"))
    args = parser.parse_args()
    result = prepare(args.data)
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "manifest.json").write_text(json.dumps(result), encoding="utf8")
    print(json.dumps(result["stats"], indent=2))
