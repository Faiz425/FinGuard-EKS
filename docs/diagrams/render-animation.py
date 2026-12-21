"""Render the FinGuard flow animation from matching diagrams.net PNG and SVG exports."""

import argparse
from bisect import bisect_right
from itertools import pairwise
from math import dist
from pathlib import Path
import re
from xml.etree import ElementTree

from PIL import Image, ImageDraw


FLOW_COLORS = {
    "#236aa9": ("private-https", "nlb-to-envoy", "envoy-to-service", "service-to-app"),
    "#008679": ("private-dns", "externaldns-to-route53"),
    "#7541a9": ("git-to-argo", "argo-to-app"),
    "#c56716": ("docker-to-ecr", "ecr-to-workers"),
    "#9c5229": ("app-to-pvc", "pvc-to-pv", "pv-to-ebs"),
    "#128861": ("prometheus-scrape", "grafana-prometheus"),
    "#24618d": ("developer-to-github", "github-to-actions", "actions-to-docker", "oidc", "lbc-service", "cert-manager-tls"),
    "#7646b2": ("actions-to-terraform", "terraform-to-vpc"),
}
FRAME_COUNT = 112
FRAME_DURATION_MS = 50


def sample_path(path):
    tokens = iter(re.findall(r"[MLQ]|-?\d+(?:\.\d+)?", path))

    def next_point():
        return float(next(tokens)), float(next(tokens))

    points = []
    for command in tokens:
        if command in ("M", "L"):
            points.append(next_point())
        elif command == "Q":
            start = points[-1]
            control = next_point()
            end = next_point()
            for step in range(1, 9):
                t = step / 8
                points.append(tuple((1 - t) ** 2 * a + 2 * t * (1 - t) * b + t ** 2 * c
                                    for a, b, c in zip(start, control, end)))
        else:
            raise ValueError(f"Unexpected diagrams.net path command {command}")
    return points


def render(png, svg, output):
    diagram = ElementTree.parse(svg).getroot()
    _, _, width, height = map(float, diagram.get("viewBox").split())
    original = Image.open(png).convert("RGB")
    scale = min(1280 / width, 856 / height)
    resized = original.resize((round(width * scale), round(height * scale)), Image.Resampling.LANCZOS)
    offset = ((1280 - resized.width) // 2, (856 - resized.height) // 2)
    canvas = Image.new("RGB", (1280, 856), "white")
    canvas.paste(resized, offset)

    groups = {element.get("data-cell-id"): element for element in diagram.iter()
              if element.get("data-cell-id")}
    flows = []
    for color_index, edges in enumerate(FLOW_COLORS.values(), start=248):
        for edge in edges:
            path = next(groups[edge].iter("{http://www.w3.org/2000/svg}path")).get("d")
            points = sample_path(path)
            lengths = [0.0]
            for a, b in pairwise(points):
                lengths.append(lengths[-1] + dist(a, b))
            flows.append((color_index, points, lengths))

    palette = canvas.quantize(colors=248)
    colors = palette.getpalette()
    for index, color in enumerate(FLOW_COLORS, start=248):
        colors[3 * index:3 * index + 3] = bytes.fromhex(color[1:])
    palette.putpalette(colors)

    frames = []
    for index in range(FRAME_COUNT):
        frame = palette.copy()
        draw = ImageDraw.Draw(frame)
        for route, (color, points, lengths) in enumerate(flows):
            passes = 1 if lengths[-1] > 400 else 2
            progress = ((index * passes / FRAME_COUNT + route * 0.11) % 1) * lengths[-1]
            segment = bisect_right(lengths, progress)
            start, end = points[segment - 1:segment + 1]
            portion = (progress - lengths[segment - 1]) / (lengths[segment] - lengths[segment - 1])
            x, y = (round((a + (b - a) * portion) * scale + shift)
                    for a, b, shift in zip(start, end, offset))
            draw.ellipse((x - 3, y - 3, x + 3, y + 3), fill=color)
            draw.point((x - 1, y - 1), fill=palette.getpixel((0, 0)))
        frames.append(frame)

    frames[0].save(output, save_all=True, append_images=frames[1:], duration=FRAME_DURATION_MS, loop=0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("png", type=Path)
    parser.add_argument("svg", type=Path)
    parser.add_argument("gif", type=Path)
    args = parser.parse_args()
    render(args.png, args.svg, args.gif)
