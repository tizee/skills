# Solver synthesis

Use a solver when the shape of the fast implementation is known and the constants
are not. The solver does not invent the design; it finds values that satisfy a
design you already justified.

Do not use a solver to find the design. If you cannot state the constraints, you
do not yet know why the implementation is fast.

## Preconditions

- The transition shape is fixed, for example `next = word[sym] >> (state & 31)`.
- Correctness is decidable on small inputs, so a wrong model is detectable.
- The constant set is small enough to search: tens of states, hundreds of bits.

## Model

Represent state offsets and symbol words as fixed-width bit vectors. Do not use
integers; the width is part of the constraint.

```python
from z3 import *

STATES = [...]                 # valid state names
CLASSES = {...}                # symbol class -> {state: next_state}

off = {s: BitVec(s, W) for s in STATES}      # offset of each state in the word
word = {c: BitVec(c, W) for c in CLASSES}    # word emitted for each class
valid = lambda x: Or([x == o for o in off.values()])

s = Solver()
s.add(*[ULT(o, W) for o in off.values()])    # offsets below the word width
s.add(Distinct(*off.values()))               # ids are unique

for c, trans in CLASSES.items():
    step = lambda o: LShR(word[c], o) & MASK  # MASK = W - 1
    for st in STATES:
        if st in trans:
            s.add(step(off[st]) == off[trans[st]])
        else:
            s.add(Not(valid(step(off[st]))))
    for e in range(W):                       # closure over invalid ids
        s.add(Or(valid(BitVecVal(e, W)), Not(valid(step(BitVecVal(e, W))))))

s.check()
m = s.model()
```

The three constraint families, in the order that matters:

1. **Correctness.** Every (state, class) pair maps to the intended successor.
2. **Shape.** Offsets are distinct and below the width; the shift is legal.
3. **Closure.** Any id that is not valid must stay invalid. This is what lets a
   bitmap replace a dedicated error state.

## Making it solve

- **Symmetry.** Fix one offset to 0. Any solution can be shifted to satisfy it.
- **Bucket first.** Merge symbols with identical transition rows into classes.
  Fewer word variables means a smaller search.
- **Bound the width.** Use `BitVec(..., 32)` and `ULT(..., 32)`, not `Int`.
- **Incremental.** Add constraint families one at a time and check after each.
  A model for the first two families is a valid partial result if closure fails.
- **Timebox.** A 15-minute solve is acceptable once. A 15-hour solve means the
  model is wrong or the alphabet is not bucketed.

## Output discipline

The solver emits data, not code. Treat it like a generated artifact.

1. The script writes a header: `static const uint32_t TABLE[256] = {...};`
2. The header is checked in.
3. CI re-runs the script and fails when the header differs.
4. The oracle test runs against the emitted header, not against the model.

Never hand-edit the emitted table. Never check in a table whose generator is
missing. A table without a generator cannot be reviewed, cannot be extended, and
cannot be trusted after a state is added.

## Pitfalls

- **The model is wrong, not the solver.** If `check()` returns `unsat`, recheck
  the transition map. Most failures are a missing row, not a hard problem.
- **Multiple models.** Any model is correct; pick one deterministically by
  adding a lexicographic objective or by sorting the output.
- **Version drift.** Pin the solver version and record the seed. Two versions can
  return different tables with identical behavior.
- **Overflow in the model.** `LShR` on a 32-bit vector discards high bits
  silently. That is intended here, but state it; the same operation in C is
  unsigned shift, which is defined.
- **Closure is easy to forget.** Without it, an invalid id can transition to a
  valid one and an error is lost. The oracle catches this only if the test
  includes error cases.

## Verify before you trust

The emitted table is a hypothesis. Run the exhaustive oracle against it and
compare with the reference implementation. A table that passes the bit-level
constraints can still violate the language's rules if the transition map was
wrong.
