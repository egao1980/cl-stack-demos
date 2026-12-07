"""The app template's program in Python: hello [-n NAME]."""
import argparse
import sys


def main() -> int:
    parser = argparse.ArgumentParser(prog="hello", description="A command-line program.")
    parser.add_argument("-n", "--name", default="world", help="who to greet")
    args = parser.parse_args()
    print(f"Hello, {args.name}!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
