# Verification and measurement

A bit-twiddling rewrite fails in ways the compiler cannot see. Test it more than
the code it replaces, and measure it in a way that another person can reproduce.

## Build the oracle first

The oracle is the slow implementation you trust. Keep it in the tree, not in a
scratch file.

- Name it as a reference: `*_ref`, `*_slow`, or a test-only build.
- One function signature for both implementations.
- A driver that takes an input and returns both outputs.
- The fast path is an optimization of the oracle, not a replacement for it.

Without an oracle you cannot distinguish "fast" from "fast and wrong".

## Exhaustive small inputs

Enumerate the whole small domain. It is cheaper than reasoning about edge cases.

| Alphabet | Length | Cases |
| --- | --- | --- |
| byte | 1 | 256 |
| byte | 2 | 65,536 |
| byte | 3 | 16,777,216 |

Three bytes are enough to catch overlong two- and three-byte forms, surrogate
halves, and every boundary between continuation classes. Add targeted longer
cases for four-byte forms, where the domain is too large to enumerate.

For each case compare the full result, not only accept or reject. A validator
that returns a prefix length must return the same prefix length.

## Differential fuzzing

Random inputs find what enumeration misses: long runs, mixed encodings, and
errors after valid prefixes.

- Generate from a biased distribution: mostly valid text, with injected errors.
- Vary the length around block boundaries (31, 32, 33, 63, 64, 65 bytes).
- Compare return values and any error positions.
- Keep the failing input as a permanent test case.

## Semantic edges

List the contract and test each item:

- empty input
- input truncated inside a sequence, at every possible offset
- error at position 0, at the last byte, and at a block boundary
- return value meaning: valid prefix length, number of consumed bytes, error code
- behavior after an error: does the caller resume, and from where

## Undefined behavior audit

Bit tricks break the language rules quietly. Check each item in the diff.

- **Shift counts.** Shift by the word width or more is undefined. Mask explicitly:
  `word >> (state & 31)`. Do not rely on hardware masking in portable code.
- **Signed shifts and overflow.** Use unsigned types for the word and the state.
- **Aliasing.** Reinterpreting a byte buffer as a wider type violates strict
  aliasing and may be unaligned. Use `memcpy` into a local, or state the
  platform guarantee.
- **Alignment.** A 32-bit load from an arbitrary address is not portable.
- **Endianness.** Any byte order assumption must be written down and guarded, or
  built with explicit shifts.
- **Integer promotion.** `uint8_t << 24` promotes to `int`; mask after the shift.
- **Table indexing.** Prove the index is in range; add an assertion in debug
  builds.

Run the suite under AddressSanitizer and UndefinedBehaviorSanitizer. Add
`-fsanitize=fuzzer` when the toolchain provides libFuzzer.

## Benchmark hygiene

- **Warm up.** Touch the table and the input before timing.
- **Repeat and take the minimum.** At least 20 runs. Minimum rejects noise;
  mean hides it.
- **Consume the result.** Store it in a `volatile` sink or print a checksum;
  otherwise the compiler deletes the work.
- **Fix one input distribution.** "Chinese text" and "ASCII" are different
  benchmarks; report the mix and the size.
- **Report the command.** Machine, compiler, flags, buffer size, and the exact
  invocation.
- **Check variance.** Above 5% between runs, the benchmark is measuring the
  machine, not the code.

## Report template

```
machine:    <cpu>, <os>
toolchain:  <compiler> <version>, <flags>
input:      <distribution>, <size>
baseline:   <impl> <ms> <GB/s>
candidate:  <impl> <ms> <GB/s>  <x> faster
state of the art: <impl> <ms> <GB/s>  <x> gap
correctness: <test suite>, <cases>, <result>
caveats:    <what the fast path does not handle>
```
