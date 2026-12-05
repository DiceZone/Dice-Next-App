"""Select the numeric version for a Dice!Next App release."""

import argparse
import re
import subprocess


VERSION = re.compile(r"v?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")


def next_version(tags):
    versions = [tuple(map(int, match.groups())) for tag in tags if (match := VERSION.fullmatch(tag))]
    if not versions:
        return "1.0.0"

    major, minor, patch = max(versions)
    if patch >= 9:
        return f"{major}.{minor + 1}.1"
    return f"{major}.{minor}.{patch + 1}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", nargs="?", default="", help="Explicit version, with optional v prefix")
    args = parser.parse_args()
    if args.version:
        match = VERSION.fullmatch(args.version)
        if not match:
            parser.error("version must be in X.Y.Z or vX.Y.Z format")
        print(".".join(match.groups()))
        return

    tags = subprocess.check_output(["git", "tag", "--list", "v*"], text=True).splitlines()
    print(next_version(tags))


if __name__ == "__main__":
    main()
