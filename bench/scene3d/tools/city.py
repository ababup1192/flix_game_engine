"""Compare CityBench logs from two builds of the engine."""
import argparse
from pathlib import Path
from statistics import median

CASES = ("small", "street", "walk", "occluded", "open", "interior")


def load(path):
    rows = [line.split() for line in path.read_text().splitlines() if line.strip()]
    if not rows or rows[-1] != ["ERRORS", "0"]:
        raise SystemExit(f"{path}: incomplete run or device errors")
    images = {}
    for i, case in enumerate(CASES):
        cpu = [list(map(int, r[2:])) for r in rows if r[:2] == ["CPU", str(i)]]
        gpu = [int(r[2]) for r in rows if r[:2] == ["GPU", str(i)]]
        frames = [(int(r[2]), r[3]) for r in rows if r[:2] == ["IMG", str(i)]]
        if [r[0] for r in cpu] != list(range(112, 208)) or len(gpu) != len(cpu):
            raise SystemExit(f"{path}: {case} missing CPU or GPU samples (timestamp-query required)")
        if [f for f, _ in frames] != list(range(176, 208, 4)):
            raise SystemExit(f"{path}: {case} missing image samples")
        for frame, digest in frames:
            images[case, frame] = digest
        _, submit, drawn, draws, total, grouped = zip(*cpu)
        print(f"{case:10} {median(submit)/1e6:7.3f} {median(gpu)/1e6:7.3f} "
              f"{median(total)/1e6:7.3f} {median(drawn):7.1f} {median(draws):5.0f} {median(grouped):7.0f}")
    return images


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", type=Path, nargs="+")
    baseline = None
    for path in parser.parse_args().logs:
        print(path)
        print("case        submit     GPU elapsed   drawn calls grouped")
        actual = load(path)
        if baseline is None:
            baseline = actual
        else:
            mismatches = [key for key, value in actual.items() if baseline[key] != value]
            if mismatches:
                raise SystemExit(f"Different RGBA checksums: {mismatches}")
            print(f"{len(actual)} RGBA checksums matched")
