from pathlib import Path

from PIL import ImageOps
import torch
from torch import nn
from torchvision import transforms as T
from torchvision.models import efficientnet_b0, EfficientNet_B0_Weights


def transform(size, training=False):
    operations = [
        T.RandomResizedCrop(size, scale=(.76, 1.0)),
        T.RandomHorizontalFlip(), T.RandomVerticalFlip(),
        T.ColorJitter(.15, .15, .12),
        T.RandomRotation(10, interpolation=T.InterpolationMode.BILINEAR, fill=(120, 120, 120)),
        T.RandomApply([T.GaussianBlur(3, sigma=(.1, .6))], p=.1),
        T.RandomPerspective(distortion_scale=.08, p=.15, fill=(120, 120, 120)),
    ] if training else [T.Resize((size, size))]
    return T.Compose([*operations, T.ToTensor(),
                      T.Normalize((.485, .456, .406), (.229, .224, .225))])


def rgb(image):
    return ImageOps.exif_transpose(image).convert("RGB")


def build(classes, pretrained=False):
    net = efficientnet_b0(weights=EfficientNet_B0_Weights.DEFAULT if pretrained else None)
    net.classifier[1] = nn.Linear(net.classifier[1].in_features, classes)
    return net


def load(path: Path, device="cpu"):
    data = torch.load(path, map_location="cpu", weights_only=True)
    labels = data["labels"]
    net = build(len(labels))
    net.load_state_dict(data["state"])
    return net.eval().to(device), labels, data["size"]


@torch.inference_mode()
def predict(model, image):
    net, labels, size = model
    tensor = transform(size)(rgb(image)).unsqueeze(0)
    values = net(tensor).softmax(dim=1)[0]
    confidence, index = values.max(0)
    return {"label": labels[index.item()], "confidence": confidence.item()}
