"""Deterministic workload used in CI. Uses a fake clock."""
from queue import JobQueue


class FakeClock:
    def __init__(self):
        self.t = 0.0

    def __call__(self):
        return self.t


def main():
    clock = FakeClock()
    q = JobQueue(["i1", "i2"], visibility_timeout=30.0, clock=clock)
    j1 = q.claim("w1")
    j2 = q.claim("w2")
    q.complete("w2", j2)
    clock.t = 31.0  # w1 is slow
    q.reap()
    j3 = q.claim("w2")
    q.complete("w1", j1)
    q.complete("w2", j3)
    print("done")


if __name__ == "__main__":
    main()
