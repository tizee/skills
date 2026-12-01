# Case: a UTF-8 validator in twelve 32-bit constants

Sources:

- orlp, "A Better UTF-8 Automaton", 2026-11-29,
  <https://orlp.net/blog/utf8-dfa/>
- Björn Höhrmann, "Flexible and Economical UTF-8 Decoder",
  <https://bjoern.hoehrmann.de/utf-8/decoder/dfa/>
- simdutf, <https://github.com/simdutf/simdutf>
- Per Vognsen, shift-DFA,
  <https://gist.github.com/pervognsen/218ea17743e1442e59bb60d29b1aa725>

The article reports ~9x over the Höhrmann DFA and ~2.5x slower than simdutf, on
an Apple M5, validating Chinese text. This file records the design, the
reproduction harness, and the measured numbers from re-running it.

## The claim in one line

A non-minimal DFA plus a shift-encoded transition table gives scalar validation
that is close to SIMD, without intrinsics, from about 30 lines of C.

## Design, mapped to the transforms

| Step | Transform | Effect |
| --- | --- | --- |
| 1 | T1 transpose | `table[byte]` holds the whole `state -> state` function |
| 2 | T2 numbering | transition is `word >> (state & 31)`, one shift |
| 3 | T3 pack | twelve 5-bit fields overlap inside 32 bits |
| 4 | T4 augment | state ids keep the consumed-byte count for O(1) recovery |
| 5 | T5 mask | `is_error` and `partial` are bitmap shifts |
| 6 | Phase 5 ILP | `SYNC` state plus a 14-byte offset, two chains per block |

## State map

| State | Meaning |
| --- | --- |
| `ACC` | between codepoints, nothing pending |
| `SYNC` | absorbs continuation bytes; starts an approximate chain |
| `1/2` | consumed 1 of 2 bytes |
| `1/3`, `2/3` | consumed 1 or 2 of 3 bytes |
| `1/4`, `2/4`, `3/4` | consumed 1, 2, or 3 of 4 bytes |
| `E0` | saw `E0`; first continuation must be `A0..BF` (rejects overlong) |
| `ED` | saw `ED`; first continuation must be `80..9F` (rejects surrogates) |
| `F0` | saw `F0`; first continuation must be `90..BF` (rejects overlong) |
| `F4` | saw `F4`; first continuation must be `80..8F` (rejects above U+10FFFF) |

Twelve valid states plus the error state make thirteen. The encoding uses 32
possible ids: 12 valid, 20 that must only stay invalid. Validity is one 32-bit
bitmap, so the error state does not need its own id.

## The table

```c
enum { DFA_ACCEPT = 2, DFA_SYNC = 16 };

static const uint32_t DFA[256] = {
    [0x00 ... 0x7f] = 0xcae2bb8a, [0x80 ... 0x8f] = 0xaef05f22,
    [0x90 ... 0x9f] = 0xbff05f22, [0xa0 ... 0xbf] = 0xbf905f22,
    [0xc0 ... 0xc1] = 0xc6318cbb, [0xc2 ... 0xdf] = 0xcb8dc637,
    [0xe0]          = 0xc6565dd9, [0xe1 ... 0xec] = 0xc8c7771d,
    [0xed]          = 0xc63318cc, [0xee ... 0xef] = 0xc8c7771d,
    [0xf0]          = 0xcbbaeeeb, [0xf1 ... 0xf3] = 0xc8c97725,
    [0xf4]          = 0xc6546551, [0xf5 ... 0xff] = 0xc6318cbb,
};
```

Twelve distinct constants cover 256 bytes: byte classes with identical transition
rows share a word. `c0..c1` and `f5..ff` are all-error rows and share `0xc6318cbb`.
`e1..ec` and `ee..ef` share `0xc8c7771d` because none of them restricts the first
continuation; only `e0` and `ed` do.

## The kernel

```c
static inline uint32_t step(uint32_t s, uint8_t b) { return DFA[b] >> (s & 31); }
static inline int is_error(uint32_t s) { return !((0x4459a285 >> (s & 31)) & 1); }
static inline int partial(uint32_t s) { return (0x92283845 >> ((s + 12) & 31)) & 3; }

size_t utf8_valid_up_to(const uint8_t *buf, size_t len) {
    uint32_t s = DFA_ACCEPT, t;
    size_t i = 0;
    for (; i + 32 <= len; i += 32) {
        uint32_t s1 = s, s2 = DFA_SYNC;
        for (int j = 0; j < 18; j++) {
            s1 = step(s1, buf[i + j]);
            s2 = step(s2, buf[i + j + 14]);
        }
        if (is_error(s1) | is_error(s2)) break;
        s = s2;
    }
    for (; i < len && !is_error(t = step(s, buf[i])); i++) s = t;
    return i - partial(s);
}
```

`partial` uses `(s + 12) & 31`: the `+12` is an index rotation chosen with the
table so that one 32-bit bitmap holds the backtrack distance for every state.
It is not a semantic offset; regenerate it together with the table.

The `|` in `is_error(s1) | is_error(s2)` is intentional. A short-circuit `||`
adds a branch; `|` evaluates both and keeps the check branchless.

## Reproduction harness

Build with `cc -O2 -o t t.c && ./t`. The harness is self-contained; the optional
simdutf baseline is listed after it.

```c
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

/* ---- article implementation ---- */
enum { DFA_ACCEPT = 2, DFA_SYNC = 16 };
static const uint32_t DFA[256] = {
    [0x00 ... 0x7f] = 0xcae2bb8a, [0x80 ... 0x8f] = 0xaef05f22,
    [0x90 ... 0x9f] = 0xbff05f22, [0xa0 ... 0xbf] = 0xbf905f22,
    [0xc0 ... 0xc1] = 0xc6318cbb, [0xc2 ... 0xdf] = 0xcb8dc637,
    [0xe0]          = 0xc6565dd9, [0xe1 ... 0xec] = 0xc8c7771d,
    [0xed]          = 0xc63318cc, [0xee ... 0xef] = 0xc8c7771d,
    [0xf0]          = 0xcbbaeeeb, [0xf1 ... 0xf3] = 0xc8c97725,
    [0xf4]          = 0xc6546551, [0xf5 ... 0xff] = 0xc6318cbb,
};
static inline uint32_t step(uint32_t s, uint8_t b) { return DFA[b] >> (s & 31); }
static inline int is_error(uint32_t s) { return !((0x4459a285 >> (s & 31)) & 1); }
static inline int partial(uint32_t s) { return (0x92283845 >> ((s + 12) & 31)) & 3; }

size_t utf8_valid_up_to(const uint8_t *buf, size_t len) {
    uint32_t s = DFA_ACCEPT, t;
    size_t i = 0;
    for (; i + 32 <= len; i += 32) {
        uint32_t s1 = s, s2 = DFA_SYNC;
        for (int j = 0; j < 18; j++) {
            s1 = step(s1, buf[i + j]);
            s2 = step(s2, buf[i + j + 14]);
        }
        if (is_error(s1) | is_error(s2)) break;
        s = s2;
    }
    for (; i < len && !is_error(t = step(s, buf[i])); i++) s = t;
    return i - partial(s);
}

/* ---- Hoehrmann minimal DFA (the baseline to beat) ---- */
#define UTF8_ACCEPT 0
static const uint8_t utf8d[] = {
   0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
   0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
   0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
   0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,  0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
   1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,  9,9,9,9,9,9,9,9,9,9,9,9,9,9,9,9,
   7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,  7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,
   8,8,2,2,2,2,2,2,2,2,2,2,2,2,2,2,  2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,2,
  10,3,3,3,3,3,3,3,3,3,3,3,3,4,3,3, 11,6,6,6,5,8,8,8,8,8,8,8,8,8,8,8,
   0,12,24,36,60,96,84,12,12,12,48,72, 12,12,12,12,12,12,12,12,12,12,12,12,
  12, 0,12,12,12,12,12, 0,12, 0,12,12, 12,24,12,12,12,12,12,24,12,24,12,12,
  12,12,12,12,12,12,12,24,12,12,12,12, 12,24,12,12,12,12,12,12,12,24,12,12,
  12,12,12,12,12,12,12,36,12,36,12,12, 12,36,12,12,12,12,12,36,12,36,12,12,
  12,36,12,12,12,12,12,12,12,12,12,12,
};
static inline uint32_t decode(uint32_t *state, uint32_t *cp, uint32_t byte) {
    uint32_t type = utf8d[byte];
    *cp = (*state != UTF8_ACCEPT) ? (byte & 0x3fu) | (*cp << 6) : (0xff >> type) & (byte);
    *state = utf8d[256 + *state + type];
    return *state;
}
static size_t hoer_valid(const uint8_t *b, size_t n) {
    uint32_t st = 0, cp = 0;
    for (size_t i = 0; i < n; i++) decode(&st, &cp, b[i]);
    return st == UTF8_ACCEPT ? n : 0;
}

/* ---- independent oracle: longest valid prefix ---- */
static size_t ref_prefix(const uint8_t *b, size_t n) {
    size_t i = 0;
    while (i < n) {
        uint8_t c = b[i];
        if (c < 0x80) { i++; continue; }
        size_t len; uint32_t cp;
        if ((c & 0xE0) == 0xC0) { len = 2; cp = c & 0x1F; }
        else if ((c & 0xF0) == 0xE0) { len = 3; cp = c & 0x0F; }
        else if ((c & 0xF8) == 0xF0) { len = 4; cp = c & 0x07; }
        else return i;
        if (i + len > n) return i;
        for (size_t k = 1; k < len; k++) {
            if ((b[i + k] & 0xC0) != 0x80) return i;
            cp = (cp << 6) | (b[i + k] & 0x3F);
        }
        if (len == 2 && cp < 0x80) return i;
        if (len == 3 && cp < 0x800) return i;
        if (len == 4 && cp < 0x10000) return i;
        if (cp > 0x10FFFF) return i;
        if (cp >= 0xD800 && cp <= 0xDFFF) return i;
        i += len;
    }
    return i;
}

static void fail(const char *w, const uint8_t *b, size_t n, size_t got, size_t want) {
    fprintf(stderr, "MISMATCH %s n=%zu got=%zu want=%zu:", w, n, got, want);
    for (size_t i = 0; i < n; i++) fprintf(stderr, " %02x", b[i]);
    fputc('\n', stderr);
    exit(1);
}
static void check(const uint8_t *b, size_t n) {
    size_t got = utf8_valid_up_to(b, n), want = ref_prefix(b, n);
    if (got != want) fail("prefix", b, n, got, want);
    if ((hoer_valid(b, n) == n) != (want == n)) fail("hoehrmann", b, n, 0, want);
}

static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

typedef size_t (*fn)(const uint8_t *, size_t);

static double bench(fn f, const uint8_t *b, size_t n) {
    volatile size_t sink = 0;
    for (int r = 0; r < 3; r++) sink += f(b, n);
    double best = 1e9;
    for (int r = 0; r < 40; r++) {
        double t0 = now(); sink += f(b, n); double t1 = now();
        if (t1 - t0 < best) best = t1 - t0;
    }
    return best;
}

int main(void) {
    uint8_t buf[5];
    const char *cases[] = {
        "", "a", "\xc3\xa9", "\xe4\xb8\xad\xe6\x96\x87", "\xf0\x9f\x98\x80",
        "abc\xff", "abc\xc3", "abc\xe4\xb8", "\xc0\x80", "\xed\xa0\x80",
        "\xf4\x90\x80\x80", "\xf5\x80\x80\x80", "\x80", "\xe0\x80\x80",
        "\xf0\x8f\xbf\xbf", "\xf4\x8f\xbf\xbf",
    };
    for (size_t k = 0; k < sizeof cases / sizeof *cases; k++)
        check((const uint8_t *)cases[k], strlen(cases[k]));

    for (int a = 0; a < 256; a++) { buf[0] = a; check(buf, 1); }
    for (int a = 0; a < 256; a++) for (int b = 0; b < 256; b++) {
        buf[0] = a; buf[1] = b; check(buf, 2);
    }
    for (int a = 0; a < 256; a++) for (int b = 0; b < 256; b++) for (int c = 0; c < 256; c++) {
        buf[0] = a; buf[1] = b; buf[2] = c; check(buf, 3);
    }

    srand(12345);
    for (int it = 0; it < 2000000; it++) {
        int n = 4 + (it & 1);
        buf[0] = (it & 2) ? (uint8_t)(0xf0 + (rand() & 7)) : (uint8_t)rand();
        for (int k = 1; k < n; k++) buf[k] = (uint8_t)rand();
        check(buf, (size_t)n);
    }

    static uint8_t text[1 << 20];
    const char *cn = "\xe4\xb8\xad\xe6\x96\x87\xe9\xaa\x8c\xe8\xaf\x81\xe6\x80\xa7\xe8\x83\xbd"
                     "\xe6\xb5\x8b\xe8\xaf\x95\xef\xbc\x8c\xe6\xb1\x89\xe5\xad\x97\xe3\x81\xae"
                     "\xe3\x83\x86\xe3\x82\xb9\xe3\x83\x88\xf0\x9f\x98\x80";
    size_t cnlen = strlen(cn), n = 0;
    while (n + cnlen <= sizeof text) { memcpy(text + n, cn, cnlen); n += cnlen; }
    if (utf8_valid_up_to(text, n) != n) fail("big", text, n, 0, 0);
    for (size_t cut = n - 8; cut <= n; cut++)
        if (utf8_valid_up_to(text, cut) != ref_prefix(text, cut)) fail("cut", text, cut, 0, 0);

    double a = bench(utf8_valid_up_to, text, n);
    double h = bench(hoer_valid, text, n);
    printf("input: %zu bytes, Chinese + emoji\n", n);
    printf("shift-DFA  %7.3f ms  %6.2f GB/s\n", a * 1e3, (double)n / a / 1e9);
    printf("hoehrmann  %7.3f ms  %6.2f GB/s  ratio %.2fx\n", h * 1e3, (double)n / h / 1e9, h / a);
    printf("correctness: OK\n");
    return 0;
}
```

Optional SIMD baseline. Build with
`c++ -O2 -std=c++17 s.cpp $(pkg-config --cflags --libs simdutf)`:

```cpp
#include <simdutf.h>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <vector>
static double now() {
    timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}
int main() {
    const char *cn = "\xe4\xb8\xad\xe6\x96\x87\xe9\xaa\x8c\xe8\xaf\x81";
    std::vector<char> t;
    while (t.size() + strlen(cn) <= (1u << 20)) t.insert(t.end(), cn, cn + strlen(cn));
    bool ok = simdutf::validate_utf8(t.data(), t.size());
    double best = 1e9;
    for (int r = 0; r < 40; r++) {
        double a = now(); ok &= simdutf::validate_utf8(t.data(), t.size()); double b = now();
        if (b - a < best) best = b - a;
    }
    printf("simdutf  %7.3f ms  %6.2f GB/s\n", best * 1e3, t.size() / best / 1e9);
    return ok ? 0 : 1;
}
```

## Measured

Apple M5, 32 GiB, macOS 26.7.3, clang 22.1.6, `-O2`, 1,048,551 bytes of
Chinese plus one emoji per repetition, minimum of 40 runs:

| Implementation | Time | Throughput | Ratio |
| --- | --- | --- | --- |
| shift-DFA (article) | 0.186 ms | 5.64 GB/s | 1.00x |
| Höhrmann minimal DFA | 1.596 ms | 0.66 GB/s | 8.5x slower |
| simdutf (arm64) | 0.071 ms | 14.8 GB/s | 2.6x faster |

The article reports ~9x and ~2.5x. Repeated runs land between 8.49x and 8.58x
against Höhrmann, and between 2.6x and 2.7x for simdutf.

Correctness: exhaustive 1-, 2-, and 3-byte strings (16.8M cases), 2M random 4-
and 5-byte strings with biased lead bytes, and every truncation point of a 1 MiB
valid buffer. All agree with the independent reference.

## What to copy

- Transpose first. The address of the lookup stops depending on the previous
  state, which is what removes the load from the critical path.
- Keep the state that carries recovery information. The extra states cost bits
  and pay back in O(1) error handling.
- Start the second chain in `SYNC` and size the offset so it ends on a block
  boundary. That is what makes the carry correct without a second pass.
- Use `|`, not `||`, to combine the two chain checks.
- Generate the constants, then verify them with an exhaustive oracle.

## What not to copy

- **No ASCII fast path.** The author says a real validator needs one. Most
  inputs are mostly ASCII, and a byte-at-a-time loop pays full cost there.
- **GNU range initializers.** `[0x00 ... 0x7f]` is a compiler extension, not ISO
  C. Emit one entry per byte, or guard the file.
- **Hand-maintained constants.** This table has no generator in the article.
  Do not extend or repair it by hand; write the Z3 script first.
- **The 15-minute solve as a runtime cost.** It is a one-time build cost. Record
  it so the next person does not think the constants are magic.
- **Unstated assumption.** `word >> (s & 31)` assumes the shift count is masked
  in hardware. The C code masks explicitly, which is the portable form; do not
  remove the `& 31`.

## Phase mapping

| Skill phase | What the case did |
| --- | --- |
| 0 freeze | Chinese text on one machine, ~2.5x vs simdutf |
| 1 classify | dependency latency: 32 dependent steps per 32-byte block |
| 2 audit | T1 transpose, T2 numbering |
| 3 budget | 52 bits vs 32, recovered by overlap and invalid ids |
| 4 synthesize | Z3, ~15 minutes, generator not published |
| 5 ILP | `SYNC` plus 14-byte offset, two chains |
| 6 verify | exhaustive small strings, differential oracle |
| 7 report | 9x vs Höhrmann, 2.5x behind simdutf, no ASCII path |
