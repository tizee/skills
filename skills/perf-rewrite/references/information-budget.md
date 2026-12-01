# Information budget

Packing fails for arithmetic reasons, not for lack of cleverness. Do the
arithmetic first; it tells you whether the design is free, possible with slack,
or impossible in the current word width.

## The arithmetic

```
naive_bits = states * ceil(log2(states))
budget     = word width in bits
gap        = naive_bits - budget
```

For UTF-8: 13 states, 4 bits per target, `13 * 4 = 52` bits, budget 32, gap 20.

A positive gap does not mean "give up". It means the encoding must recover 20
bits from slack.

## Where the slack comes from

| Source | What it gives | What it costs |
| --- | --- | --- |
| Unused state ids | Ids that never appear as a target | Correctness constraints on invalid ids |
| Invalid encodings | "Any value that is not valid" replaces a dedicated error state | One validity bitmap |
| Field overlap | Bits shared between fields read at different offsets | A solver to find a legal layout |
| Implicit constants | Start state, accept state, chunk size | Must be documented, not discovered |
| Modulo arithmetic | Free `% 32` from hardware shift masking | An explicit `& 31` in the source |

The UTF-8 design uses four of the five: 32 possible ids for 12 valid states, 20 ids
that only have to stay invalid; overlapping 5-bit fields; and `& 31` for the
modulo.

## Why modulo 32 makes it worse

If the transition is `word >> state`, the shift amount is masked to the word
width, so a state id is meaningful only in `[0, 32)`. That forces 5 bits per
field instead of 4. The nominal 52-bit problem becomes 65 bits before slack.

This is the usual shape of the constraint: the fast instruction imposes a modulo,
the modulo forces a wider field, the wider field creates the gap. Write the gap
down before searching.

## When packing does not fit

Try these in order. Each has a cost; name it in the report.

1. **Widen the word.** `uint64_t` gives 64 bits at 2 KiB of table. Still one
   load; still L1. The win may be smaller, not zero.
2. **Reduce the state count.** Merge states that differ only in a derived fact.
   This usually costs T4 (error recovery), so trade deliberately.
3. **Split the alphabet.** Two tables selected by a coarse test add a branch on
   the critical path. Measure before accepting.
4. **Change the shape.** A two-level shift, a multiply, or a byte permute may fit
   where one shift does not. Verify that the replacement costs one operation, not
   three.

If none fit, the design is not available at this word width. Say so and move to
the dependency-chain route (Phase 5), which does not need packing.

## Table footprint

The budget is not only the register. A 256-entry `uint32_t` table is 1 KiB and
stays in L1 on every mainstream core. A 256-entry `uint64_t` table is 2 KiB,
which also fits; the difference is one load width, not cache residency.

Footprint matters when the table is indexed by a wider symbol or multiplied by a
second dimension. In that case, bucket symbols into classes so the index is small
and the table is dense.

## Check your numbers

Before writing code, state these four values in the design notes:

- state count and bits per field
- word width and resulting gap
- source of slack, with the constraint that makes it legal
- table size in bytes and the expected cache level

If any value is missing, the encoding is a guess. A guess is what the solver is
for.
