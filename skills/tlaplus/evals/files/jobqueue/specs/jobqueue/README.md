# JobQueue spec

Question: can one job be in flight for two workers at once?

Run: `java -cp tla2tools.jar tlc2.TLC -config JobQueue.cfg JobQueue.tla`

Result: TLC passes NoDoubleClaim and EventuallyDone with 2 workers, 2 items.
