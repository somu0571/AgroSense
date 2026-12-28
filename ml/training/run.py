"""Train with validation-based checkpoint selection. Test only the saved checkpoint."""
import argparse
import json
import os
from pathlib import Path
import random
import time

from PIL import Image
import torch
from torch.utils.data import DataLoader, Dataset

from ml.model import build, load, rgb, transform


class Leaves(Dataset):
    def __init__(self, root, rows, size, train):
        self.root, self.rows = root, rows
        self.process = transform(size, train)

    def __len__(self):
        return len(self.rows)

    def __getitem__(self, index):
        path, target = self.rows[index]
        with Image.open(self.root / path) as img:
            return self.process(rgb(img)), target


@torch.inference_mode()
def evaluate(net, batches, device):
    net.eval()
    expected, predicted = [], []
    for x, y in batches:
        logits = net(x.to(device, memory_format=torch.channels_last))
        expected.extend(y.tolist())
        predicted.extend(logits.argmax(1).cpu().tolist())
    return expected, predicted


def report(expected, predicted, labels):
    from sklearn.metrics import accuracy_score, classification_report, confusion_matrix
    ids = list(range(len(labels)))
    result = classification_report(expected, predicted, labels=ids, target_names=labels,
                                   output_dict=True, zero_division=0)
    return dict(accuracy=accuracy_score(expected, predicted), macro=result["macro avg"],
                per_class={key: result[key] for key in labels}, labels=labels,
                confusion_matrix=confusion_matrix(expected, predicted, labels=ids).tolist())


def train(args, manifest, batches, device, path):
    labels = manifest["labels"]
    net = build(len(labels), pretrained=not args.scratch)
    if not args.scratch:
        for layer in net.features[:5]:
            layer.requires_grad_(False)
    net.to(device, memory_format=torch.channels_last)
    optimizer = torch.optim.AdamW(filter(lambda p: p.requires_grad, net.parameters()),
                                  lr=.001, weight_decay=.01)
    schedule = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, args.epochs)
    counts = torch.bincount(torch.tensor([i for _, i in manifest["train"]]))
    criterion = torch.nn.CrossEntropyLoss(weight=(counts.float().mean()/counts).sqrt().to(device))
    scaler = torch.amp.GradScaler(device, enabled=device == "cuda")
    best, stale = -1, 0
    for epoch in range(args.epochs):
        start = time.monotonic()
        net.train()
        if not args.scratch:
            net.features[:5].eval()
        for step, (x, y) in enumerate(batches("train", args.size)):
            optimizer.zero_grad(set_to_none=True)
            with torch.autocast(device, enabled=device == "cuda"):
                loss = criterion(net(x.to(device, memory_format=torch.channels_last)), y.to(device))
            scaler.scale(loss).backward()
            scaler.step(optimizer)
            scaler.update()
            if step % 100 == 0:
                print(f"Epoch {epoch+1} batch {step} loss {loss.item():.4f}", flush=True)
        schedule.step()
        truth, predictions = evaluate(net, batches("val", args.size), device)
        score = sum(a == b for a, b in zip(truth, predictions)) / len(truth)
        print(f"Validation accuracy {score:.5f} in {time.monotonic()-start:.1f}s", flush=True)
        if score > best:
            best, stale = score, 0
            torch.save(dict(state=net.state_dict(), labels=labels, size=args.size,
                            epoch=epoch+1, val_accuracy=score), path.with_suffix(".tmp"))
            path.with_suffix(".tmp").replace(path)
            (args.out / "classes.json").write_text(json.dumps(labels, indent=2))
        else:
            stale += 1
            if args.patience and stale >= args.patience:
                break


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", type=Path, default=Path("PlantVillage"))
    parser.add_argument("--out", type=Path, default=Path("artifacts"))
    parser.add_argument("--size", type=int, default=192)
    parser.add_argument("--batch", type=int, default=48)
    parser.add_argument("--workers", type=int, default=0)
    parser.add_argument("--epochs", type=int, default=5)
    parser.add_argument("--patience", type=int, default=3, help="Stop after stagnant validations, zero disables")
    parser.add_argument("--scratch", action="store_true")
    parser.add_argument("--evaluate", action="store_true", help="Evaluate an existing model only")
    args = parser.parse_args()
    os.environ.setdefault("TORCH_HOME", str(args.out / "torch"))
    manifest = json.loads((args.out / "manifest.json").read_text(encoding="utf8"))
    random.seed(manifest["seed"])
    torch.manual_seed(manifest["seed"])
    device = "cuda" if torch.cuda.is_available() else "cpu"
    # Small per-image transforms are cheaper without a thread pool when the GPU runs the network.
    torch.set_num_threads(1 if device == "cuda" else min(6, torch.get_num_threads()))
    print("Training device:", device, flush=True)
    path = args.out / "model.pt"
    loaders = {}

    def batches(key, size):
        if key not in loaders:
            loaders[key] = DataLoader(Leaves(args.data, manifest[key], size, key == "train"),
                                      shuffle=key == "train", batch_size=args.batch,
                                      num_workers=args.workers, persistent_workers=args.workers > 0,
                                      pin_memory=device == "cuda")
        return loaders[key]

    if not args.evaluate:
        train(args, manifest, batches, device, path)
        loaders.clear()
    net, labels, size = load(path, device)
    if manifest["labels"] != labels:
        raise ValueError("Class order differs from checkpoint")
    result = report(*evaluate(net, batches("test", size), device), labels)
    (args.out / "metrics.json").write_text(json.dumps(result, indent=2))
    print("Test accuracy:", result["accuracy"], "macro:", result["macro"])


if __name__ == "__main__":
    main()
