---- MODULE SpecTrace ----
\* Trace validation: check that an implementation log is a behavior of Spec.
\* Copy next to Spec.tla, rename both, and edit Matches. Run with:
\*   bash <skill-dir>/scripts/tlc-trace SpecTrace.tla SpecTrace.cfg run.ndjson
\* tlc-trace generates TraceData.tla (the `Trace` sequence) from the log.
EXTENDS Spec, Sequences, TLC, TraceData

VARIABLE i
traceVars == <<vars, i>>

\* One disjunct per logged event type. Pin every value the code chose
\* (arguments and, where logged, the observed state after the step) so that
\* Matches is not looser than the log. A loose Matches accepts any log.
Matches(e) ==
    \/ /\ e.event = "Claim"
       /\ Claim(e.w)
       /\ <<e.w, e.j>> \in inFlight'
    \/ /\ e.event = "Complete"
       /\ Complete(e.w, e.j)

\* Actions the code performs but does not log (for example, a timeout that
\* fires inside a library). Keep this FALSE unless the log is partial: every
\* silent action widens what the trace check accepts.
Silent == FALSE

\* Print each new longest matched prefix; tlc-trace reads the last one.
RecordProgress ==
    IF i' > TLCGet(1)
    THEN TLCSet(1, i') /\ PrintT(<<"TRACE_MATCHED", i'>>)
    ELSE TRUE

TraceInit == Init /\ i = 0 /\ TLCSet(1, 0)

TraceNext ==
    \/ /\ i < Len(Trace)
       /\ Matches(Trace[i + 1])
       /\ i' = i + 1
       /\ RecordProgress
    \/ Silent /\ UNCHANGED i

TraceSpec == TraceInit /\ [][TraceNext]_traceVars

\* Violated exactly when some behavior consumed the whole log (ACCEPTED).
TraceNotFullyMatched == i < Len(Trace)
====
