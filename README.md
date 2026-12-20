# vforge

A pure-V, cross-platform fuzzing engine. One binary, no runtime dependencies,
Windows as a first-class platform.

**Status: M1 plus pulled-forward M3/M4 features.** Coverage-guided fuzzing with
a shared corpus queue, power schedules, SanCov feedback, CmpLog auto-dictionary,
Redqueen-lite comparison solving, grammar-based generation and mutation,
persistent corpora, crash/corpus minimization and findings reports. Persistent
execution, distributed mode and a TUI are next.

## Requirements

- V 0.5.2 or newer
- For coverage-guided targets: clang (the target-side runtime shim is
  `runtime/vfrt.c`)

## Build

```sh
v -o vforge.exe cmd/vf
```

## Quick start

`vforge` speaks V's harness convention (see `doc/fuzzing.md` in the V repo): a
harness is an ordinary program that reads a file path from `os.args[1]` or
stdin, and exits non-zero on a bug.

```sh
vforge fuzz --target ./harness.exe --seeds ./seeds -- @@
```

Driving a V harness through the V compiler:

```sh
vforge fuzz --target D:\MyProjects\v\v.exe --seeds ./seeds -- run harness_fuzz.v @@
```

From a config file:

```sh
vforge run vforge.example.json
```

## Coverage-guided targets

Build the target with clang SanCov and link the runtime shim. The portable mode
is `trace-pc`; `trace-pc-guard` works where the linker synthesizes the guard
section (ELF and Mach-O). Adding `trace-cmp` enables comparison feedback:

```sh
clang -O1 -g -fsanitize-coverage=trace-pc,trace-cmp target.c runtime/vfrt.c -o target.exe
```

The engine sets `VF_MAP_PATH`, `VF_MAP_SIZE` and `VF_CMP_PATH` for the target.
The shim writes coverage and comparison logs when the target exits normally;
crashes are detected by the engine from the exit status. Targets that are not
instrumented simply produce no coverage, and the run degrades to blackbox
mutation (or pass `--no-coverage` explicitly).

## Commands

```
vforge fuzz --target <cmd> [options] [-- target args...]
vforge gen --grammar <file> [--output <dir>] [--count <n>]
vforge tmin <file> --target <cmd> [-- target args...]
vforge cmin --corpus <dir> --target <cmd> [options]
vforge report [--dir <fuzz-out>] [--out <report.md>]
vforge run <config.json>
vforge version
```

## Options

| Flag | Default | Meaning |
| --- | --- | --- |
| `--target` | required | Target executable |
| `--seeds` | `./seeds` | Seed corpus directory |
| `--output` | `./fuzz-out` | Artifact directory |
| `--workers` | `1` | Parallel worker threads |
| `--iterations` | unlimited | Total executions before stopping |
| `--timeout` | `1000` | Per-execution timeout in milliseconds |
| `--max-len` | `4096` | Maximum input length |
| `--seed` | `0` | RNG seed; each worker derives its own stream |
| `--dict` | none | Dictionary file, one token per line |
| `--grammar` | none | EBNF grammar for generation and mutation |
| `--schedule` | `rare` | `fast`, `explore`, `exploit`, `rare`, `coe`, `lin`, `quad` |
| `--map-size` | `65536` | Coverage bitmap size |
| `--no-coverage` | off | Disable coverage feedback |
| `--diff` | none | Reference target for differential fuzzing |
| `--quiet` | off | Disable the live progress line |
| `--fail-on-finding` | off | Exit 1 when crashes, hangs or divergences were found |

Everything after `--` is passed to the target. An argument equal to `@@` is
replaced with the input file path; without `@@`, the input is delivered on
stdin.

## Grammar fuzzing

`--grammar` takes an EBNF file with rules, alternatives, sequences, literals,
references, grouping, `[ optional ]`, `{ repetition }` and `* + ?` postfixes:

```ebnf
start = "GET " path " HTTP/1.1\r\n" { header } "\r\n" ;
path = "/" { segment } ;
segment = letter | digit | "-" | "_" ;
header = name ": " value "\r\n" ;
name = letter { letter } ;
value = { letter | digit | " " } ;
letter = "a" | "b" | "c" ;
digit = "0" | "1" | "2" ;
```

In `fuzz` mode the grammar is one mutation source: a percentage of mutations are
freshly generated from it. `vforge gen` writes a pure grammar corpus instead:

```sh
vforge gen --grammar tests/grammars/url.ebnf --output seeds --count 100
```

## Config file

`vforge run <file.json>` accepts the same settings:

```json
{
  "target": ["./magic.exe"],
  "seeds": "./tests/seeds",
  "output": "./fuzz-out",
  "workers": 2,
  "iterations": 1000,
  "timeout_ms": 500,
  "max_len": 64,
  "dict": "./tests/dicts/magic.dict",
  "grammar": "./tests/grammars/url.ebnf",
  "schedule": "rare",
  "map_size": 65536
}
```

## Output

```
fuzz-out/
  corpus/
    <content-hash>.bin      # every coverage-interesting input
  crashes/
    <signature>.bin         # crashing input
    <signature>.log         # exit code, timing, stdout, stderr
  coverage/
    <seed>-<worker>.map     # per-worker coverage bridge files
```

Corpus files are ordinary seed inputs: resume with
`--seeds fuzz-out/corpus`. Signatures normalize addresses and numbers and hash
the first lines of stderr, so the same bug from different inputs lands in one
file. Every input is saved, so a finding is always replayable even when two
bugs share a signature.

## How it works

- A splitmix64 RNG per worker makes mutation streams reproducible from
  `--seed` and the worker id.
- Mutations are stacked havoc: bit flips, byte arithmetic, interesting values,
  block fill, dictionary overwrite and insert, block insert/duplicate/delete,
  splicing, and grammar generation.
- The corpus is a shared queue of coverage-interesting inputs. A worker keeps
  its own virgin bitmap, so the hot path has no shared-memory contention;
  entries are added under a lock and deduplicated by content.
- `rare` and the other schedules assign energy from path rarity, depth, edge
  count and execution speed.
- Each worker runs one target at a time in its own process, polling for
  completion so a hang is killed at `--timeout` instead of stalling the run.
- The SanCov shim records edge coverage and comparison operands. Comparison
  tokens grow the dictionary, and a bounded breadth-first cmp stage tries
  input-to-state replacements (Redqueen-lite).
- Crash signatures are deduplicated under a lock; the first input for each
  signature is written to disk.
- Shared counters use V's `shared` values and `lock` blocks; the race detector
  (`v -race`) is part of CI.

## Demos in the repo

- `tests/targets/magic.c` - a target with a magic-prefix crash.
- `tests/dicts/magic.dict` - the token that reaches it.
- `tests/seeds/aaaa` - a neutral seed.
- `tests/grammars/url.ebnf` - a URL grammar for generation.

## Roadmap

- M2: forkserver, persistent harnesses, Job Objects on Windows
- M3: format-aware mutation (JSON, protobuf, length/checksum fixups), custom
  mutator protocol
- M4: exploitability classification, HTML report
- M5: TUI, Prometheus metrics, distributed coordinator/worker
- M6: differential and metamorphic oracles

## License

MIT
