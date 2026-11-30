---- MODULE JobQueue ----
\* Work queue used by the worker pool (jobqueue/queue.py).
EXTENDS Naturals, FiniteSets

CONSTANTS Items, Workers

VARIABLE queue, inFlight, done

vars == <<queue, inFlight, done>>

Init ==
    /\ queue = Items
    /\ inFlight = {}
    /\ done = {}

\* Map: JobQueue.claim
Claim(w) ==
    /\ \E j \in queue:
        /\ queue' = queue \ {j}
        /\ inFlight' = inFlight \cup {<<w, j>>}
        /\ UNCHANGED done

\* Map: JobQueue.complete
Complete(w, j) ==
    /\ <<w, j>> \in inFlight
    /\ inFlight' = inFlight \ {<<w, j>>}
    /\ done' = done \cup {j}
    /\ UNCHANGED queue

Next ==
    \/ \E w \in Workers: Claim(w)
    \/ \E w \in Workers: \E j \in Items: Complete(w, j)

Fairness ==
    \A w \in Workers:
        WF_vars(Claim(w) \/ \E j \in Items: Complete(w, j))

Spec == Init /\ [][Next]_vars /\ Fairness

TypeOK ==
    /\ queue \subseteq Items
    /\ inFlight \subseteq Workers \X Items
    /\ done \subseteq Items

\* Safety: a job is never in flight for two workers at once.
NoDoubleClaim ==
    \A j \in Items:
        Cardinality({w \in Workers : <<w, j>> \in inFlight}) <= 1

\* Liveness: every job is eventually done.
EventuallyDone ==
    \A j \in Items: <>(j \in done)

====
