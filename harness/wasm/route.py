import sys
from time import monotonic_ns

if sys.version_info[:3] != (3, 15, 3):
    raise RuntimeError(sys.version)


def route(size, seed):
    # Dijkstra with ten cyclic buckets for edge costs 1 through 9.
    n = size * size
    cost = [1 + ((i * 97 + seed * 13) ^ (i * i + seed)) % 9 for i in range(n)]
    dist = [10 * n] * n
    dist[0] = 0
    queue = [[] for _ in range(10)]
    queue[0].append(0)
    current = 0
    pending = 1
    while pending:
        bucket = queue[current % 10]
        if not bucket:
            current += 1
            continue
        i = bucket.pop()
        pending -= 1
        if dist[i] != current:
            continue
        x = i % size
        for j in (i - size, i + size, i - 1 if x else -1, i + 1 if x + 1 < size else -1):
            if 0 <= j < n:
                alt = current + cost[j]
                if alt < dist[j]:
                    dist[j] = alt
                    queue[alt % 10].append(j)
                    pending += 1
    return dist[-1], sum(dist)


print("READY", sys.implementation.name, sys.platform, flush=True)
samples = []
for trial in range(6):
    start = monotonic_ns()
    result = route(16, 73)
    elapsed = monotonic_ns() - start
    if result != (105, 15148) or elapsed <= 0:
        raise RuntimeError((result, elapsed))
    samples.append(elapsed)
print("OK", *result, *samples)
