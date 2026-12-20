# vforge

A pure-V, cross-platform fuzzing engine. One binary, no runtime dependencies,
Windows as a first-class platform.

**Status: M0.** Blackbox mutation fuzzing with multi-worker execution, timeout
handling, crash deduplication and artifact saving. Coverage-guided execution
(SanCov and AFL shared memory), triage, structure-aware mutation and distributed
mode come next.

## Requirements

- V 0.5.2 or newer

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

Replay a saved crash by running the harness on it directly:

```sh
v run harness_fuzz.v fuzz-out/crashes/<signature>.bin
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

Everything after `--` is passed to the target. An argument equal to `@@` is
replaced with the input file path; without `@@`, the input is delivered on
stdin.

## Output

```
fuzz-out/
  crashes/
    <signature>.bin   # crashing input
    <signature>.log   # exit code, timing, stdout, stderr
```

Signatures normalize addresses and numbers and hash the first lines of stderr,
so the same bug from different inputs lands in one file. Every input is saved,
so a finding is always replayable even when two bugs share a signature.

## How it works

- A splitmix64 RNG per worker makes mutation streams reproducible from
  `--seed` and the worker id.
- Mutations are stacked havoc: bit flips, byte arithmetic, interesting values,
  block fill, dictionary overwrite, block insert/duplicate/delete, and splicing
  from the seed corpus.
- Each worker runs one target at a time in its own process, polling for
  completion so a hang is killed at `--timeout` instead of stalling the run.
- Crash signatures are deduplicated under a lock; the first input for each
  signature is written to disk.
- Shared counters use V's `shared` values and `lock` blocks; the race detector
  (`v -race`) is part of CI.

## Roadmap

- M1: coverage-guided feedback (SanCov, AFL shared memory), queue, power
  schedules, calibration, trimming
- M2: forkserver, persistent harnesses, Job Objects on Windows
- M3: structure-aware and grammar mutation, custom mutator protocol
- M4: triage, minimization, reports
- M5: TUI, metrics, distributed coordinator/worker
- M6: CmpLog, auto-dictionary, differential and metamorphic oracles

## License

MIT
