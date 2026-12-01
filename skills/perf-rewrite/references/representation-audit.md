# Representation audit

The hot loop is slow because of what it must compute, not because of how the
compiler schedules it. This file lists the transforms that change what must be
computed. Apply them in order; stop at the first one that removes the bottleneck.

## Procedure

1. Write the per-symbol dataflow. For one element, list every value that depends
   on the value produced by the previous element.
2. That list is the critical path. Everything not on it can be precomputed or
   moved off the path.
3. For each item on the path, ask four questions in this order:
   - Can the table be transposed so the lookup depends only on the symbol?
   - Can the numbering make the operation an arithmetic identity?
   - Can the value be packed into the same word as its neighbors?
   - Can the value be stored in the state instead of recomputed?
4. Pick the transform that removes the most work from the path. One transform
   per iteration; re-measure after each.

## T1 -- Transpose the table

```
before:  (State x Symbol) -> State      table[state][symbol]
after:   Symbol -> (State -> State)     table[symbol] >> state
```

The address of a transposed lookup depends only on the symbol. Loads for several
symbols can issue before the previous state arrives, so they leave the critical
path. The critical path becomes one shift.

Applies when the state count is small enough that one `State -> State` function
fits a register: `states * ceil(log2 states) <= word width`, or after T3.

Cost: the table is `alphabet x word` bytes. For 256 symbols and 32-bit words that
is 1 KiB, which stays in L1. Do not transpose when the alphabet is large and
sparse; bucket symbols into equivalence classes first.

## T2 -- Choose the numbering

State ids are not arbitrary. Pick them so the transition is a single operation.

```c
next = table[symbol] >> (state & 31);   /* 32 states, shift counts wrap */
```

Hardware masks shift counts to the word width, so `state % 32` is free; write the
mask explicitly to avoid undefined behavior in C. The numbering must satisfy:
each state's field starts below the word width, and the field for `next` sits
where the shift lands.

When the ids cannot be chosen by hand, the constraint is small enough for a
solver. See [solver-synthesis.md](solver-synthesis.md).

## T3 -- Pack fields with overlap

One word can hold several fields if they are read at different offsets.

```
word = [ next(ACC) | next(SYNC) | next(1/2) | ... ]
        ^ bits overlap where two fields never need distinct values at the same time
```

Overlap is legal when the overlapping bits are never read as two different
values. The UTF-8 table reaches twelve 5-bit fields inside 32 bits this way.

Pack only along the read pattern. A word that is cheap to decode but expensive to
regenerate is a maintenance trap; see the generator rule in
[solver-synthesis.md](solver-synthesis.md).

## T4 -- Augment the state

Store the fact you would otherwise recompute.

UTF-8 example: do not merge `1/3` and `1/2`. Keeping the number of consumed bytes
in the state id makes error recovery a shift and a mask instead of a rescan:

```c
int partial(uint32_t s) { return (0x92283845 >> ((s + 12) & 31)) & 3; }
```

Applies when a later operation needs a property of the path taken, not only the
current verdict. Cost: more states, which raises the bit budget from T3.

Do not augment with values that can be derived from the current symbol or cheaply
recomputed; every state adds bits to every table entry.

## T5 -- Precompute a mask

Replace a comparison or a branch with a bit test.

```c
int is_error(uint32_t s) { return !((0x4459a285 >> (s & 31)) & 1); }
```

Applies when the condition is a set membership over a small fixed domain. The
bitmap becomes part of the generated artifacts and must be regenerated with the
table.

Cost: one extra constant per predicate, and a 32-bit limit on the domain.

## Choosing a transform

| Observation | Transform |
| --- | --- |
| Table indexed by (state, symbol), serial lookup | T1 |
| Transition is a table lookup followed by another lookup | T1 + T2 |
| Encoding does not fit the word | T3 |
| Error reporting or recovery needs a rescan | T4 |
| Per-symbol compare or branch on a small set | T5 |
| Bottleneck is cache misses, not work | none of these |

## What the transforms do not buy

They do not reduce allocation, improve branch prediction on unpredictable
control flow, or fix memory layout. If the profile points there, this skill is
the wrong tool. They also do not help when the input is dominated by a cheap
common case: add that fast path first, because the transforms below it only
matter for the remaining input.
