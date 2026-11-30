---- MODULE Lease ----
\* Leader lease over a KV store. Time is abstract: a lease is either live or
\* expired. Question: can two nodes believe they are leader at once?
EXTENDS Naturals, FiniteSets

CONSTANTS Nodes, None

VARIABLES holder, live, leader

vars == <<holder, live, leader>>

Init ==
    /\ holder = None
    /\ live = FALSE
    /\ leader = [n \in Nodes |-> FALSE]

\* Map: Node.TryAcquire
Acquire(n) ==
    /\ \/ holder = None
       \/ ~live
       \/ holder = n
    /\ holder' = n
    /\ live' = TRUE
    /\ leader' = [m \in Nodes |-> m = n]

\* Map: Node.Renew
Renew(n) ==
    /\ holder = n
    /\ holder' = n
    /\ live' = TRUE
    /\ UNCHANGED leader

\* The TTL passes without a renew. The holder notices on its next IsLeader.
Expire ==
    /\ live
    /\ live' = FALSE
    /\ leader' = [m \in Nodes |-> FALSE]
    /\ UNCHANGED holder

Next ==
    \/ \E n \in Nodes: Acquire(n) \/ Renew(n)
    \/ Expire

Spec == Init /\ [][Next]_vars

TypeOK ==
    /\ holder \in Nodes \cup {None}
    /\ live \in BOOLEAN
    /\ leader \in [Nodes -> BOOLEAN]

AtMostOneLeader ==
    Cardinality({n \in Nodes : leader[n]}) <= 1
====
