# Lease spec

Question: can two nodes believe they are leader at the same time?

Run: `java -cp tla2tools.jar tlc2.TLC -config Lease.cfg Lease.tla`

Result: TLC passes (AtMostOneLeader holds) with 2 nodes.
