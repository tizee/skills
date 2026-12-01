/*
 * Deliberately slow JSON string scanner, used by the perf-rewrite evals.
 *
 * Contract: scan_json_string(p, n) reads a JSON string body that starts at p[0]
 * (the byte after the opening quote). It returns the number of body bytes, up to
 * the first unescaped '"', or (size_t)-1 when:
 *   - the input ends before the closing quote,
 *   - a byte below 0x20 appears unescaped,
 *   - an escape is invalid or truncated.
 * Bytes >= 0x80 are accepted as opaque; UTF-8 validity is not checked here.
 *
 * Build and bench:
 *   cc -O2 -DBENCH_MAIN -o escape escape.c && ./escape
 */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static int is_hex(unsigned char c) {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

size_t scan_json_string(const unsigned char *p, size_t n) {
    size_t i = 0;
    while (i < n) {
        unsigned char c = p[i];
        if (c == '"') {
            return i;
        }
        if (c < 0x20) {
            return (size_t)-1;
        }
        if (c == '\\') {
            if (i + 1 >= n) {
                return (size_t)-1;
            }
            unsigned char e = p[i + 1];
            if (e == 'u') {
                if (i + 5 >= n) {
                    return (size_t)-1;
                }
                for (int k = 0; k < 4; k++) {
                    if (!is_hex(p[i + 2 + k])) {
                        return (size_t)-1;
                    }
                }
                i += 6;
                continue;
            }
            if (strchr("\"\\/bfnrt", (int)e) == NULL) {
                return (size_t)-1;
            }
            i += 2;
            continue;
        }
        i++;
    }
    return (size_t)-1;
}

#ifdef BENCH_MAIN
static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

static int self_test(void) {
    struct { const char *body; size_t want; } cases[] = {
        {"abc\"", 3},
        {"\"", 0},
        {"abc", (size_t)-1},
        {"a\\\"b\"", 4},
        {"\\n\\t\\\\\"", 6},
        {"\\u00e9\"", 6},
        {"\\u00e", (size_t)-1},
        {"\\x\"", (size_t)-1},
        {"a\x01\"", (size_t)-1},
        {"a\xc3\xa9z\"", 4},
    };
    for (size_t k = 0; k < sizeof cases / sizeof *cases; k++) {
        size_t got = scan_json_string((const unsigned char *)cases[k].body,
                                      strlen(cases[k].body));
        if (got != cases[k].want) {
            fprintf(stderr, "self test %zu: got %zu want %zu\n", k, got, cases[k].want);
            return 1;
        }
    }
    return 0;
}

int main(void) {
    static unsigned char body[1 << 20];
    const size_t target = 900000;
    size_t n = 0;
    for (size_t i = 0; i < target; i++) {
        if (i % 4096 == 0) {
            memcpy(body + n, "\\u00e9", 6);
            n += 6;
        } else if (i % 97 == 0) {
            memcpy(body + n, "\\n", 2);
            n += 2;
        } else {
            body[n++] = (unsigned char)('a' + (i % 26));
        }
    }
    body[n] = '"';
    size_t total = n + 1;

    if (self_test() != 0) {
        return 1;
    }

    volatile size_t sink = 0;
    for (int r = 0; r < 3; r++) {
        sink += scan_json_string(body, total);
    }
    double best = 1e9;
    for (int r = 0; r < 30; r++) {
        double t0 = now();
        sink += scan_json_string(body, total);
        double t1 = now();
        if (t1 - t0 < best) best = t1 - t0;
    }
    if (sink == 0) {
        fprintf(stderr, "unreachable\n");
    }
    printf("scan_json_string: %zu body bytes, %.3f ms, %.1f MB/s\n",
           n, best * 1e3, (double)n / best / 1e6);
    return 0;
}
#endif
