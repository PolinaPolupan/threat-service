import csv
import math
import sys

jtl_file = sys.argv[1] if len(sys.argv) > 1 else "performance/results/results.jtl"

with open(jtl_file, newline="") as f:
    rows = list(csv.DictReader(f))

if not rows:
    sys.exit("ERROR: JMeter produced no samples")

errors = sum(row["success"].lower() == "false" for row in rows)
error_rate = errors / len(rows) * 100

times = sorted(int(row["elapsed"]) for row in rows)
p95 = times[math.ceil(0.95 * len(times)) - 1]

print(f"Samples: {len(rows)}")
print(f"Errors: {errors}")
print(f"Error rate: {error_rate:.2f}%")
print(f"p95: {p95} ms")

if error_rate > 1:
    sys.exit("FAILED: error rate exceeds 1%")

if p95 > 500:
    sys.exit("FAILED: p95 exceeds 500 ms")

print("PASSED: performance thresholds satisfied")
