"""Reproduce the embedded Metal parameters from the pinned Anime4K GLSL file.

Read only numeric coefficients, never run the input. Default to a byte-for-byte
check of the bundled Metal shader. Pass --output to write a separate copy.
"""
import argparse
import hashlib
import re
from pathlib import Path

SHA256 = "4c53ec2e287908f7ee7bcb266b0170421626d663576468b7d7dafc62962649a4"
SHADER = Path(__file__).resolve().parents[1] / "Resources" / "Upscale.metal"


def vector(values):
    if len(values) != 4:
        raise ValueError("Expected four coefficients")
    return "half4(" + ", ".join(str(float(x)) + "h" for x in values) + ")"


def parameters(block, index):
    weights = {}
    pattern = r"mat4\(([^)]+)\) \* go_([01])\(([-.012]+), ([-.012]+)\)"
    for coeffs, sign, dx, dy in re.findall(pattern, block):
        values = coeffs.split(", ")
        if len(values) != 16:
            raise ValueError("Invalid matrix")
        columns = (vector(values[j:j+4]) for j in range(0, 16, 4))
        weights[int(float(dx)), int(float(dy)), int(sign)] = "half4x4(" + ", ".join(columns) + ")"
    if len(weights) != (9 if index == 0 else 18):
        raise ValueError("Missing convolution coefficients")
    bias = re.search(r"result \+= vec4\(([^)]+)\)", block).group(1)
    yield vector(bias.split(", "))
    for x in (-1, 0, 1):
        for y in (-1, 0, 1):
            yield weights[x, y, 0]
            if index:
                yield weights[x, y, 1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    source = args.source.read_bytes()
    if hashlib.sha256(source).hexdigest() != SHA256:
        parser.error("The upstream GLSL file differs from the pinned version")
    blocks = source.decode().split("//!DESC")
    template = SHADER.read_text()
    if not template.startswith(blocks[0]):
        parser.error("Missing upstream license")
    values = [value for i in range(4) for value in parameters(blocks[i+1], i)]
    pattern = r"(?m)(?<=half4 sum = )half4\([^;]+\)|(?<=sum \+= )half4x4\([^;]+?\)(?= \* )"
    if len(re.findall(pattern, template)) != len(values):
        parser.error("Unexpected Metal kernel layout")
    replacements = iter(values)
    rebuilt = re.sub(pattern, lambda _: next(replacements), template)
    if args.output:
        args.output.write_text(rebuilt)
    elif rebuilt != template:
        parser.error("Embedded parameters differ from the upstream file")
    else:
        print("PASS: 63 convolution matrices, 4 bias vectors and the original license")


if __name__ == "__main__":
    main()
