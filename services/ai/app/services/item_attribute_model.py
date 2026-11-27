"""Trainable attribute heads. No label is inferred from a listing selection."""
import torch
from torch import nn
from torchvision.models import efficientnet_b0

CONTRACT = 'renthub-item-attributes-v1'
PREPROCESSING = 'foreground-rgb-224-imagenet-v1'


class AttributeCNN(nn.Module):
    def __init__(self, labels, backbone=None):
        super().__init__()
        backbone = backbone if backbone is not None else efficientnet_b0(weights=None)
        self.features = backbone.features
        self.pool = nn.AdaptiveAvgPool2d(1)
        self.heads = nn.ModuleDict({name: nn.Linear(1280, len(values))
                                    for name, values in labels.items()})

    def forward(self, images):
        features = self.features(images)
        pooled = self.pool(features).flatten(1)
        return {name: head(pooled) for name, head in self.heads.items()}


def masked_loss(outputs, targets, masks):
    """Unknown, obscured and unannotated parts never become negative labels."""
    total = outputs['object'].sum() * 0
    for name, logits in outputs.items():
        if name == 'object':
            known = masks[name].bool()
            if known.any():
                total = total + nn.functional.cross_entropy(logits[known], targets[name][known].long())
        else:
            loss = nn.functional.binary_cross_entropy_with_logits(logits, targets[name].float(), reduction='none')
            mask = masks[name].float()
            total = total + (loss * mask).sum() / mask.sum().clamp_min(1)
    return total


def grad_cam(model, tensor, head, index):
    """Actual gradients of a selected head logit, not a component bounding box."""
    features = model.features(tensor.detach().clone().requires_grad_(True))
    score = model.heads[head](model.pool(features).flatten(1))[0, index]
    gradients = torch.autograd.grad(score, features)[0]
    activation = (features * gradients.mean((2, 3), keepdim=True)).sum(1).relu()
    activation = nn.functional.interpolate(activation.unsqueeze(1), size=(224, 224),
                                            mode='bilinear', align_corners=False)[0, 0]
    maximum = activation.max()
    if maximum <= 0 or not torch.isfinite(activation).all():
        return None
    return (activation / maximum).detach().cpu().numpy()
