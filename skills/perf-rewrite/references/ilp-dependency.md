# ILP and dependency chains

A serial automaton retires one symbol per dependent step. On a modern core that
step is a load-to-use latency, roughly 4 to 5 cycles, while the core can start
several independent chains per cycle. This is the largest single win available
once the per-symbol work is small.

## Model

```
latency-bound:     time = n * L                  (L = dependent step latency)
throughput-bound:  time = n / issue_rate
chains:            time = n * L / k              (k independent chains)
```

Measure which one you are in. If the kernel already saturates the load ports,
extra chains add contention and nothing else.

## Breaking the chain

1. Add a state that absorbs continuation symbols without knowing where the
   codepoint started. Call it `SYNC`.
2. Start `k-1` extra chains a fixed offset into the block, in `SYNC`.
3. Size the offset so each chain's window ends exactly on a block boundary.
4. Carry the state of the last chain into the next block.

The first chain starts from the true carried state. The extra chains are
approximate at their start; the offset must place every approximate symbol inside
a window that another chain validates exactly.

### Safety obligation

State and check these three claims in the design notes:

- **Coverage.** Every byte lies in at least one exactly-validated window.
- **Approximation bound.** An approximate chain is wrong only for the first
  `max_symbol_width` symbols of its window.
- **Error visibility.** An error in the approximate prefix falls inside an
  exactly-validated window, so it is reported before the carried state is used.

If you cannot state all three, do not ship the parallel loop.

## UTF-8 layout

```
block:  i ................................................ i+31
s1:     |------------ 18 bytes, exact --------------------|
s2:                          |------ 18 bytes, SYNC ------|
                             i+14                       i+31
overlap: i+14..i+17 (4 bytes = max codepoint length)
```

`s2` may mis-handle `i+14..i+17`; `s1` validates `i..i+17` exactly. After at most
4 bytes, `s2` is synchronized and its final state is correct. The carry into the
next block is `s2`, which ends exactly at `i+32`.

Cost: 36 lookups per 32 bytes instead of 32. Critical path: 18 steps instead of
32. The trade is 1.125x work for 1.78x less latency, which is why the article
measures "almost twice" rather than 1.78x.

## Limits

- **Error position.** The parallel loop reports that a block failed, not where.
  Fall back to the scalar loop from the block start to recover the exact offset.
- **Short inputs.** Below one block, use the scalar path; the setup cost dominates.
- **Output dependence.** If the kernel must return a position or a partial state
  for every symbol, the chains are not independent and this does not apply.
- **Port pressure.** Two chains double the loads per byte. On a core with one load
  port, the chain is no longer the limit and the gain disappears.

## Measure the right thing

Report both: symbols per second and dependent steps per block. A throughput gain
without a shorter chain means the win came from somewhere else, and the reasoning
in the design notes is wrong.
