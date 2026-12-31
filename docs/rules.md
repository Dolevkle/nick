# What enforces each rule

Blood's guides hold many rules. This page lists the ones that apply to an app like Nick and names what
catches a violation. Rules only for people who work on the Blood compiler are left out.

`blood-lint.json` accepts five keys: `allow`, `affine`, `lexicon`, `cache_keys` and `blood_repo`. All
five switch built-in rules. There is no way to add a rule, so ours live in `tools/gate/rules.blood`.

## Held by the compiler

| Rule | Refusal |
|---|---|
| Decisions never wire up files, clocks, sockets or C | `caps: []` and no `ffi` in `nick/package.blood` |
| State access at the call site: `mut x`, `move x` | `cannot_mutate_immutable_borrow`, `moved_read_param` |
| Do not use a value after moving it | `use_after_move` |
| Do not write to a place while something views it | `live_view`, `call_aliases` |
| A view never outlives what it views | `view_escapes`, `region_escape_return` |
| Release every linear handle once | `linear_not_consumed` |
| Name every failure in `fails` | `unhandled_failure` |
| Wire services only at `main` and tests | `service_wiring`, `missing_provider` |
| Declare every foreign symbol | `Ffi.symbols` |
| No `as`, no `+` on text, no block comments | `syntax_error` |
| Cover every variant in a `match` | exhaustiveness check |
| Only redaction can make something exportable | `priv` fields on `Secrets` and `Grab` |
| The timing log cannot hold screen content | `Note` has no text field |
| Arithmetic does not wrap silently | trap `integer_overflow` |
| Blood and the native code agree on every call, event number and struct | clang and swiftc, through the written header `nick/mac/native/edge.h` |

## Held by `blood lint`

`blood lint` exits 0 when it only has advice, and the naming rules are advice. Our gate fails on advice too.

| Rule | Lint |
|---|---|
| No unused locals, parameters, `needs` or `fails` | `unused_local`, `unused_closure_param`, `unused_needs`, `unused_fails` |
| No public code that only tests call | `unwired_export` |
| Do not swallow an error | `silent_catch`, `empty_catch_swallow`, `silent_try_discard` |
| Every test asserts, without sleeping or branching around it | `assertless_test`, `sleep_in_test`, `conditional_assert` |
| Borrow before you clone | `clone_in_loop`, `needless_clone`, `needless_get_cloned`, `redundant_self_copy` |
| Keep `Copy` types at 64 bytes or less | `large_copy_struct` |
| Do not remove from the front in a loop | `remove_front_in_loop` |
| Reuse a buffer in a loop | `loop_transient_buffer` |
| Use an enum, not a `bool` parameter | `bool_param_flag` |
| Two text parameters side by side are easy to swap | `swappable_str_params` |
| Do not block inside a task | `blocking_sleep_in_task` |
| No leftover to-do notes | `todo_left_in_prod` |
| Full words, no stutter, no `make_*` or `of_*` | the `lexicon` rules, which we switch on |

## Held by our gate

Each has a planted violation in `tools/gate/rules_tests.blood`.

| Rule | Ours |
|---|---|
| No trailing `;` | `TrailingSemicolon` |
| Write `pub` or `priv` on every item | `BareItem` |
| Tests live in `*_tests.blood` | `InlineTest` |
| No tests of one hand-picked example. A test states what holds for any input, and only model and contract tests are exempt | `ExampleTest` |
| No `std.Unsafe` | `UnsafeService` |
| No `_` arm beside enum variants, so a new variant breaks the build | `WildcardArm` |
| No retired syntax | `RetiredForm` |
| No `dbg` outside tests | `LeftoverDebug` |
| Getters are bare nouns | `GetterPrefix` |
| No comments in any language, unless one line links to an outside rule | `Comment` |
| No switched-off lint, silenced warning or dead `#if 0` code | `Silenced` |
| Every file is of a kind the scan can read | `UnknownKind` |
| No `util`, `misc`, `helpers` or `common` | `GrabBagFile` |
| Decisions never ask their caller for a clock, file or socket | `HostInCore`, since `caps: []` allows a `needs` |
| Foreign calls only in `nick/mac`, and in `tools/live` for the live test | `ForeignCall`, `ForeignSource` |
| The macOS layer never opens a connection | `NetworkUse` |
| The macOS layer never writes a file | `FrameToDisk` |
| The macOS layer asks apps where things are, never what they say | `AppText` |
| `AGENTS.md` stays under 8 KiB, its links work, and it cites symbols, not line numbers | `LongAgentGuide`, `BrokenLink`, `LineReference` |
| The skill uses the Blood version we pin. CI reads the pin through `tools/setup.sh` | `VersionDrift` |
| The scan really read the repo, and the licence files are there | `MissingFile` |

`WildcardArm` exists because the built-in `wildcard_enum_match` only runs on the compiler's own code.

`NetworkUse`, `FrameToDisk` and `AppText` search for known names. They catch an honest mistake. They do not stop
someone determined to hide a call.

## Held by running the app

| Rule | Check |
|---|---|
| The app and its Swift library build | `tools/build.sh`, inside the gate, into `build/check` so the app you use is not replaced while it runs |
| One approval lasts for the next build, and a stranger cannot use it | `tools/keeps_approval.sh`, inside the gate |
| Reading stays accurate and no private detail gets out, at five screen sizes | `tools/screens.sh` |
| Rows, sentences and paragraphs match what a page says | `tools/audit/read.sh`, then `tools/audit/run.sh`. It reports and has no limit |
| A password field hides what is under it, in the picture and in the text | `nick/things_tests.blood` |
| A session leaves nothing behind in the real Mac code, and a stale page or grab is refused. What one reading hid stays hidden, and a late reading never replaces a newer one | `nick/mac/desk_tests.blood`, on a still picture |
| The freeze is fast, clicks and keys stop at the overlay, Esc ends it, the drop arrives | `tools/live.sh` |

The screens and the audit need Chrome, and the live run needs an unlocked screen. CI runs none of them.

## Left as prose

| Rule | Why no check holds it |
|---|---|
| Model states so bad ones cannot exist | A judgment about the domain |
| Name things so the code needs no comment | Needs a reader |
| Test titles are sentences, with one assert per fact | A check would only count words |
| Split a file when it mixes ideas, not at a line count | Needs a reader |
| Measure before you tune, with old and new runs interleaved | About how you work, not the code |
| Clamp before converting an integer, since conversions wrap | The compiler allows wrapping and has no lint for it |
| Collect outside text as bytes before you cut it, since a cut inside a character traps | No lint. Property tests feed non-ASCII text instead |
| Use `std.SecureMap` for keys an attacker can choose | A check cannot tell whose keys they are |
| Keep a buffer alive while C holds it | The compiler does not see what C keeps |
