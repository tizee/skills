"""In-memory job queue used by our worker pool."""
import threading


class JobQueue:
    def __init__(self, jobs, visibility_timeout=30.0, clock=None):
        self._lock = threading.Lock()
        self._queue = list(jobs)
        self._in_flight = {}  # job -> (worker, claimed_at)
        self._done = set()
        self._timeout = visibility_timeout
        self._clock = clock

    def claim(self, worker):
        with self._lock:
            if not self._queue:
                return None
            job = self._queue.pop(0)
            self._in_flight[job] = (worker, self._clock())
            return job

    def complete(self, worker, job):
        with self._lock:
            self._in_flight.pop(job, None)
            self._done.add(job)

    def reap(self):
        """Called periodically: return timed-out jobs to the queue."""
        with self._lock:
            now = self._clock()
            for job, (worker, claimed_at) in list(self._in_flight.items()):
                if now - claimed_at > self._timeout:
                    self._queue.append(job)
                    del self._in_flight[job]
