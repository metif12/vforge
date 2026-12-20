# vforge

A pure-V, cross-platform fuzzing engine. One binary, no runtime dependencies,
Windows as a first-class platform.

**Status: M1.** Coverage-guided fuzzing with a shared corpus queue, power
schedules, SanCov feedback, dictionary mutation and JSON config. Triage,
structure-aware mutation, persistent execution and distributed mode come next.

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
section (ELF and Mach-O):

```sh
clang -O1 -g -fsanitize-coverage=trace-pc,trace-cmp target.c runtime/vfrt.c -o target.exe
```

The engine sets `VF_MAP_PATH` and `VF_MAP_SIZE` for the target. The shim writes
the bitmap when the target exits normally; crashes are detected by the engine
from the exit status. Targets that are not instrumented simply produce no
coverage, and the run degrades to blackbox mutation (or pass `--no-coverage`
explicitly).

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
| `--schedule` | `rare` | `fast`, `explore`, `exploit`, `rare`, `coe`, `lin`, `quad` |
| `--map-size` | `65536` | Coverage bitmap size |
| `--no-coverage` | off | Disable coverage feedback |

Everything after `--` is passed to the target. An argument equal to `@@` is
replaced with the input file path; without `@@`, the input is delivered on
stdin.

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
  "schedule": "rare",
  "map_size": 65536
}
```

## Output

```
fuzz-out/
  crashes/
    <signature>.bin   # crashing input
    <signature>.log   # exit code, timing, stdout, stderr
  coverage/
    <seed>-<worker>.map
```

Signatures normalize addresses and numbers and hash the first lines of stderr,
so the same bug from different inputs lands in one file. Every input is saved,
so a finding is always replayable even when two bugs share a signature.

## How it works

- A splitmix64 RNG per worker makes mutation streams reproducible from
  `--seed` and the worker id.
- Mutations are stacked havoc: bit flips, byte arithmetic, interesting values,
  block fill, dictionary overwrite, block insert/duplicate/delete, and splicing
  from the corpus.
- The corpus is a shared queue of coverage-interesting inputs. A worker keeps
  its own virgin bitmap, so the hot path has no shared-memory contention;
  entries are added under a lock and deduplicated by content.
- `rare` and the other schedules assign energy from path rarity, depth, edge
  count and execution speed.
- Each worker runs one target at a time in its own process, polling for
  completion so a hang is killed at `--timeout` instead of stalling the run.
- Crash signatures are deduplicated under a lock; the first input for each
  signature is written to disk.
- Shared counters use V's `shared` values and `lock` blocks; the race detector
  (`v -race`) is part of CI.

## Demos in the repo

- `tests/targets/magic.c` - a target with a magic-prefix crash.
- `tests/dicts/magic.dict` - the token that reaches it.
- `tests/seeds/aaaa` - a neutral seed.

## Roadmap

- M2: forkserver, persistent harnesses, Job Objects on Windows
- M3: structure-aware and grammar mutation, custom mutator protocol
- M4: triage, minimization, reports
- M5: TUI, metrics, distributed coordinator/worker
- M6: CmpLog, auto-dictionary, differential and metamorphic oracles

## License

MIT
