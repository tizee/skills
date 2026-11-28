---
urls:
  - https://rust-lang.github.io/api-guidelines/flexibility.html
  - https://doc.rust-lang.org/std/borrow/enum.Cow.html
  - https://doc.rust-lang.org/book/ch04-00-understanding-ownership.html
  - https://doc.rust-lang.org/nomicon/subtyping.html
  - https://github.com/rust-lang/rust/issues/164250
  - https://docs.rs/slotmap/latest/slotmap/
---

# Ownership & Borrowing

## Goals

- Make ownership and allocation decisions explicit in function signatures.
- Give callers control over when and whether data is cloned.
- Use `Cow` when a function genuinely needs borrowed-or-owned flexibility, not as a default.

## Guidance

- **If you need ownership, take ownership.** A function that will store or return owned data should accept owned types. Taking `&str` and immediately calling `.to_string()` inside hides the allocation from the caller.
- **If you only read, borrow.** Accept `&T` or `&str` / `&[T]` when the function does not need to keep the data.
- **Use `Cow` for genuine borrowed-or-owned flexibility.** `Cow` is appropriate when most calls can avoid allocation (borrowed path) but some callers need to pass owned data. If every caller always clones anyway, just take `String`.
- **Avoid `Cow` that immediately calls `into_owned`.** That defeats the purpose -- you pay the `Cow` complexity with none of the benefit. Take the owned type directly.
- **Watch for hidden clones in APIs.** A function taking `&T` that internally clones to store the value violates caller-controls-cloning. The API lies about its cost.

## Anti-Pattern: Hidden Clone

```rust
// Caller thinks this is cheap (takes a reference), but it allocates.
pub fn add_tag(tags: &mut Vec<String>, tag: &str) {
    tags.push(tag.to_string()); // hidden allocation
}
```

## Positive Pattern: Take Ownership

```rust
// Caller sees the ownership transfer and decides when to allocate.
pub fn add_tag(tags: &mut Vec<String>, tag: String) {
    tags.push(tag);
}
```

## Positive Pattern: Cow for Real Flexibility

```rust
use std::borrow::Cow;

// Most callers pass &str (zero-copy); some pass owned String.
pub fn add_tag(tags: &mut Vec<String>, tag: Cow<'_, str>) {
    tags.push(tag.into_owned());
}

// Typical usage:
add_tag(&mut tags, Cow::Borrowed("static-tag"));
add_tag(&mut tags, Cow::Owned(dynamic_string));
```

## Anti-Pattern: Cow That Always Owns

```rust
// Every call site builds an owned string, then wraps it in Cow.
// The Cow adds complexity without benefit.
fn process(input: Cow<'_, str>) -> String {
    let owned = input.into_owned(); // always clones or moves
    owned.to_uppercase()
}
```

Just take `String` or `&str` depending on whether you need ownership.

## Cow as a Performance Optimization

`Cow` shines in "usually borrow, occasionally own" hot paths. The core idea: defer allocation until you know mutation is actually needed. If the common case is pass-through, you avoid cloning entirely.

### String Processing: Normalize Only When Needed

```rust
use std::borrow::Cow;

/// Normalize a path by stripping trailing slashes.
/// Most paths are already clean -- avoid allocating for them.
fn normalize_path(path: &str) -> Cow<'_, str> {
    if path.ends_with('/') {
        // Rare case: allocate and modify.
        Cow::Owned(path.trim_end_matches('/').to_string())
    } else {
        // Common case: zero-copy, just borrow the input.
        Cow::Borrowed(path)
    }
}

// 90% of calls return Borrowed (zero allocation).
// 10% of calls return Owned (one allocation, only when truly needed).
```

This pattern applies anywhere a function transforms input conditionally: escaping special characters, case-normalizing, trimming whitespace, URL-encoding. The key property is that **most inputs pass through unchanged**.

### Return Cow From Functions, Not as Parameters

`Cow` is most valuable as a **return type** -- it lets the function decide at runtime whether to allocate. As a parameter type, it is often unnecessary because `&str` or `Into<String>` are simpler:

```rust
// Good: Cow as return type -- function decides borrow vs own.
fn escape_html(input: &str) -> Cow<'_, str> {
    if input.contains(['<', '>', '&', '"']) {
        Cow::Owned(input
            .replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
            .replace('"', "&quot;"))
    } else {
        Cow::Borrowed(input) // no special chars, zero-copy
    }
}

// Questionable: Cow as parameter when Into<String> is simpler.
fn set_name(name: Cow<'_, str>) { /* ... */ }
// Better:
fn set_name(name: impl Into<String>) { /* ... */ }
```

### Cow in Collections: Shared Configuration

When many entries share the same default value, `Cow` avoids duplicating the default string:

```rust
use std::borrow::Cow;

struct Entry<'a> {
    label: Cow<'a, str>,
    value: i64,
}

fn build_entries(items: &[(Option<&str>, i64)]) -> Vec<Entry<'_>> {
    items.iter().map(|(label, value)| Entry {
        label: match label {
            Some(l) => Cow::Borrowed(*l),
            None => Cow::Borrowed("default"), // static str, no alloc
        },
        value: *value,
    }).collect()
}
```

### Cow With `to_mut()`: Lazy Clone-on-Write

`Cow::to_mut()` clones the borrowed data only on first mutable access -- subsequent mutations reuse the owned allocation:

```rust
use std::borrow::Cow;

fn maybe_append(base: &str, suffix: Option<&str>) -> Cow<'_, str> {
    let mut result = Cow::Borrowed(base);
    if let Some(s) = suffix {
        // First call to to_mut() clones base; second call reuses.
        result.to_mut().push_str(s);
    }
    result // Borrowed if suffix was None, Owned otherwise.
}
```

### When NOT to Use Cow

- **All callers always mutate.** Just take `String` or `Vec<T>`.
- **All callers always borrow.** Just take `&str` or `&[T]`.
- **The type is `Copy`.** `Cow<'_, i32>` is pointless -- copying an `i32` is cheaper than the `Cow` enum overhead.
- **You call `into_owned()` immediately.** The `Cow` wrapper adds complexity with no benefit.
- **The hot path is not allocation-sensitive.** If the function runs once at startup, the `Cow` complexity is not worth the zero-copy gain.

### Decision Guide

| Situation | Use |
| --- | --- |
| Function transforms input, most inputs unchanged | `Cow` return type |
| Function needs owned data, caller might have `&str` or `String` | `impl Into<String>` parameter |
| Collection where most entries share a common borrowed value | `Cow` field |
| Every caller will allocate anyway | `String` / `Vec<T>` directly |
| Only reading, never owning | `&str` / `&[T]` |

## Anti-Pattern: Cloning in Loops

```rust
// Each iteration clones the config -- O(n) allocations.
for item in &items {
    let cfg = config.clone(); // expensive if config is large
    process(item, &cfg);
}
```

If the loop body only reads config, borrow instead:

```rust
for item in &items {
    process(item, &config); // zero-copy
}
```

If mutation is needed per iteration, consider restructuring so only the changing parts are cloned.

## Restructure Ownership Instead of Appeasing the Borrow Checker

When porting pointer-heavy C/C++ code (game engines, pathfinding grids, graphs, state machines) or resolving borrow conflicts on hot paths, the path of least resistance is to silence `rustc` with defensive `.clone()` calls or `Arc<Mutex<T>>` wrappers. The result compiles with little or no `unsafe` and passes unit tests, while multiplying per-frame heap allocations and lock overhead by an order of magnitude.

A borrow conflict on a hot path is a data-layout signal, not a prompt to clone or lock.

### Anti-Pattern: Defensive Clone and Gratuitous `Arc<Mutex<T>>` on a Hot Path

```rust
// Literal translation of C++ shared pointers / mutable world access:
// clones the nav grid to read it while mutating units, and locks each unit.
struct World {
    nav_grid: NavGrid,
    units: Vec<Arc<Mutex<Unit>>>,
}

fn tick(world: &mut World) {
    let grid_copy = world.nav_grid.clone(); // full heap clone every frame
    for unit in &world.units {
        let mut u = unit.lock().unwrap();   // atomic lock traffic per unit
        u.step(&grid_copy);
    }
}
```

### Positive Patterns: Four Low-Cost Alternatives

Pick the simplest pattern that removes the aliasing conflict:

1. **Split structs / disjoint field borrows.** Borrow read-only context and mutable targets separately instead of taking `&mut World` through a monolithic method.

```rust
struct World {
    nav_grid: NavGrid,
    units: Vec<Unit>,
}

fn tick(world: &mut World) {
    // Rust splits borrows across distinct struct fields at zero cost.
    let grid = &world.nav_grid;
    for unit in &mut world.units {
        unit.step(grid);
    }
}
```

2. **Typed index handles into flat storage (`Vec` / arena / `slotmap`).** Replace C++ raw-pointer graphs and `Rc<RefCell<T>>` webs with `Copy` handles indexing contiguous storage. Use `slotmap` (generational indices) when items are inserted and deleted freely so stale handles fail safely instead of aliasing a reused slot.

```rust
#[derive(Copy, Clone, Eq, PartialEq, Hash)]
struct UnitId(u32);

struct Unit {
    target: Option<UnitId>, // Copy handle -- no pointer, no Rc, no lock
    pos: [f32; 2],
}
```

3. **Two-phase update (read-then-apply).** When updating one item requires reading sibling items in the same collection, run a read-only pass that emits small `Copy` commands/deltas into a reused buffer, then apply mutations in a second pass. Avoid cloning the whole collection or wrapping each element in `Mutex`.

4. **Data-oriented layout (SoA / ECS).** When subsystems touch disjoint fields per tick (e.g., movement updates `positions` from `velocities`; combat reads `positions` and writes `health`), store hot fields in parallel arrays so each pass takes disjoint `&[A]` and `&mut [B]` slices with strong cache locality.

## Lifetime Elision and Explicit Annotations

Rust elides lifetimes in common patterns: single reference parameter, or `&self`/`&mut self` with one other reference. When explicit annotations are needed:

- Use descriptive names (`'data`, `'conn`) when multiple lifetimes need distinction.
- Avoid overusing `'static` in generic bounds -- it often indicates a design that forces unnecessary ownership.
- Keep lifetime annotations minimal; if the compiler doesn't require them, removing them improves readability.

## Drop Must Not Let Values Escape

`Drop::drop` runs implicitly, so the borrow checker sees no call site where it can check bounds. Keep `drop` to releasing resources the value owns: close, notify, flush, decrement. Do not move generic `T` out of `self` into anything that outlives `self`: a `static`, a global registry, a channel, a `thread::spawn`, or `mem::forget`.

This is a style rule and a soundness guard. rust-lang/rust#164250 (`I-unsound`, present for about 11 years) shows the risk. A struct bound such as `T: 'static` is not checked when a field gets its value by covariant assignment. A `Drop` impl that stores `T` in a global can then keep a dangling reference, all in safe code. `#![forbid(unsafe_code)]` does not catch it.

### Anti-Pattern: Drop Moves `T` Into a Global

```rust
static KEPT: Mutex<Vec<Box<dyn Any + Send>>> = Mutex::new(Vec::new());

struct Q<T: 'static + Send>(Option<T>);

impl<T: 'static + Send> Drop for Q<T> {
    fn drop(&mut self) {
        if let Some(t) = self.0.take() {
            KEPT.lock().unwrap().push(Box::new(t)); // T escapes `self`
        }
    }
}

let l = String::from("short-lived");
let mut q = Q(None);
q.0 = Some(&l); // compiles: `T = &'short String` despite `T: 'static`
// `l` and `q` drop -> KEPT holds a dangling `&String` (use-after-free).
```

### Positive Pattern: Escape Through an Explicit Method

```rust
struct Q<T>(Option<T>);

impl<T: Send + 'static> Q<T> {
    /// Moves the value into the global keep-list.
    fn keep(mut self) {
        if let Some(t) = self.0.take() {
            KEPT.lock().unwrap().push(Box::new(t));
        }
    }
}

let l = String::from("short-lived");
let mut q = Q(None);
q.0 = Some(&l);
q.keep(); // error[E0597]: `l` does not live long enough
```

The call site makes the compiler check `T: 'static`. Also follow the general rule: put bounds on the `impl` that needs them, not on the struct.

### Do Not Treat the Compiler as a Proof

Safe Rust excludes UB only if the compiler is sound, and rustc has known soundness holes. See the open issues with the [`I-unsound`](https://github.com/rust-lang/rust/labels/I-unsound) label. Most of these holes need strange code such as variance tricks, implied bounds, or a `Drop` with side effects. So:

- Write plain code. Do not use lifetime or variance tricks to make borrowck accept a design.
- If a design compiles but you think it should not, believe your reasoning. Reduce it to a minimal case and run it under Miri or ASan (`RUSTFLAGS=-Zsanitizer=address`, nightly).

## Interior Mutability and Shared Ownership: Use an Escalation Ladder

Interior mutability (`Cell`, `RefCell`, `Mutex`, `RwLock`) shifts borrow checking from compile time to runtime:

- `RefCell` panics on conflicting borrows at runtime.
- `Mutex` / `RwLock` adds atomic traffic, blocks, or deadlocks if misused.
- `Arc<Mutex<T>>` in single-threaded or deterministically ticked code pays heap indirection, atomic refcount churn, and lock overhead purely to dodge compile-time ownership design.

Escalate only as far as the real concurrency and aliasing requirements demand:

| Step | Mechanism | When to use |
| --- | --- | --- |
| 1 | Disjoint borrows (`&T`, `&mut U`) | Default for all single-threaded and frame-synchronous code |
| 2 | Index handles (`Vec` / arena / `slotmap`) or two-phase update | Graphs, entity relationships, C/C++ pointer-graph ports |
| 3 | `Cell<T>` (for `Copy` types) or scoped `RefCell<T>` | Rare single-threaded shared mutation where restructuring is worse |
| 4 | Message passing / channels | Cross-thread ownership handoff without shared locks |
| 5 | `Arc<Mutex<T>>` / `RwLock<T>` | Genuine multi-threaded shared mutable state; keep locks coarse-grained and outside inner loops |

## Detecting Ownership Smells

Look for these patterns during review:

- `.clone()` / `.to_string()` / `.to_owned()` inside a function that takes `&T` and stores or returns the owned form.
- `Cow` parameters where `into_owned()` is called unconditionally.
- Excessive `.clone()` to satisfy the borrow checker -- especially cloning large structs or collections on hot paths instead of splitting borrows, using index handles, or applying two-phase updates.
- Cloning inside loops when borrowing would suffice.
- `Arc<Mutex<T>>` or `Rc<RefCell<T>>` used to share state across modules in single-threaded or deterministically scheduled code, or locking inside per-item hot loops.
- Literal C/C++ pointer-graph ports using `Rc<RefCell<T>>` / `Arc<Mutex<T>>` instead of flat storage + typed index handles.
- `'static` bounds where a shorter lifetime would work.
- A `Drop` impl that moves `T` out of `self` into a `static`, a registry, a channel, or a spawned thread.
