import os
import vforge

struct Cli {
mut:
	target          string
	target_args     []string
	seeds           string = './seeds'
	output          string
	workers         int = 1
	iterations      int
	timeout_ms      int = 1000
	max_len         int = 4096
	seed            u64
	dict_path       string
	schedule        string = 'rare'
	map_size        int    = 65536
	coverage        bool   = true
	corpus          string
	report_dir      string
	report_out      string
	grammar         string
	grammar_rule    string = 'start'
	count           int
	max_depth       int = 16
	positionals     []string
	diff_cmd        string
	quiet           bool
	fail_on_finding bool
}

fn main() {
	args := os.args[1..]
	if args.len == 0 {
		print_usage()
		return
	}
	match args[0] {
		'version' {
			println('vforge 0.1.0')
		}
		'help', '--help', '-h' {
			print_usage()
		}
		'fuzz' {
			cli := parse_args(args[1..]) or { fail(err, 2) }
			if cli.target == '' {
				fail(error('--target is required'), 2)
			}
			run_fuzz(cli)
		}
		'tmin' {
			cli := parse_args(args[1..]) or { fail(err, 2) }
			if cli.target == '' || cli.positionals.len == 0 {
				fail(error('usage: vforge tmin <file> --target <cmd>'), 2)
			}
			run_tmin(cli)
		}
		'cmin' {
			cli := parse_args(args[1..]) or { fail(err, 2) }
			if cli.target == '' || cli.corpus == '' {
				fail(error('usage: vforge cmin --corpus <dir> --target <cmd>'), 2)
			}
			run_cmin(cli)
		}
		'report' {
			cli := parse_args(args[1..]) or { fail(err, 2) }
			run_report(cli)
		}
		'gen' {
			cli := parse_args(args[1..]) or { fail(err, 2) }
			if cli.grammar == '' {
				fail(error('--grammar is required'), 2)
			}
			run_gen(cli)
		}
		'run' {
			if args.len < 2 {
				eprintln('error: run needs a config file')
				exit(2)
			}
			run_config(args[1])
		}
		else {
			eprintln('unknown command: ${args[0]}')
			print_usage()
			exit(2)
		}
	}
}

@[noreturn]
fn fail(err IError, code int) {
	eprintln('error: ${err.msg()}')
	exit(code)
}

fn parse_args(args []string) !Cli {
	mut cli := Cli{}
	mut i := 0
	for i < args.len {
		a := args[i]
		if a == '--' {
			i++
			for i < args.len {
				cli.target_args << args[i]
				i++
			}
			break
		}
		if a.starts_with('--') {
			key := a[2..]
			if key == 'no-coverage' {
				cli.coverage = false
				i++
				continue
			}
			if key == 'quiet' {
				cli.quiet = true
				i++
				continue
			}
			if key == 'fail-on-finding' {
				cli.fail_on_finding = true
				i++
				continue
			}
			if i + 1 >= args.len {
				return error('missing value for --${key}')
			}
			val := args[i + 1]
			i += 2
			match key {
				'target' { cli.target = val }
				'seeds' { cli.seeds = val }
				'output' { cli.output = val }
				'workers' { cli.workers = val.int() }
				'iterations' { cli.iterations = val.int() }
				'timeout' { cli.timeout_ms = val.int() }
				'max-len' { cli.max_len = val.int() }
				'seed' { cli.seed = val.u64() }
				'dict' { cli.dict_path = val }
				'schedule' { cli.schedule = val }
				'map-size' { cli.map_size = val.int() }
				'corpus' { cli.corpus = val }
				'dir' { cli.report_dir = val }
				'out' { cli.report_out = val }
				'grammar' { cli.grammar = val }
				'rule' { cli.grammar_rule = val }
				'count' { cli.count = val.int() }
				'max-depth' { cli.max_depth = val.int() }
				'diff' { cli.diff_cmd = val }
				else { return error('unknown flag --${key}') }
			}
			continue
		}
		cli.positionals << a
		i++
	}
	if cli.workers < 1 {
		return error('--workers must be at least 1')
	}
	if cli.timeout_ms < 1 {
		return error('--timeout must be at least 1')
	}
	if cli.max_len < 1 {
		return error('--max-len must be at least 1')
	}
	if cli.map_size < 1 {
		return error('--map-size must be at least 1')
	}
	return cli
}

fn run_fuzz(cli Cli) {
	dict := vforge.load_dict(cli.dict_path) or { fail(err, 1) }
	sch := vforge.parse_schedule(cli.schedule) or {
		fail(error('unknown schedule: ${cli.schedule}'), 2)
	}
	out := if cli.output == '' { './fuzz-out' } else { cli.output }
	loaded := vforge.grammar_from_file(cli.grammar) or { fail(err, 1) }
	opts := vforge.Options{
		target:          vforge.Target{
			cmd:        cli.target
			args:       cli.target_args
			timeout_ms: cli.timeout_ms
		}
		seeds:           cli.seeds
		output:          out
		workers:         cli.workers
		iterations:      cli.iterations
		max_len:         cli.max_len
		seed:            cli.seed
		dict:            dict
		schedule:        sch
		map_size:        cli.map_size
		coverage:        cli.coverage
		grammar:         loaded.grammar
		grammar_rule:    cli.grammar_rule
		diff_cmd:        cli.diff_cmd
		progress:        !cli.quiet
		fail_on_finding: cli.fail_on_finding
	}
	run_options(opts)
}

fn run_config(path string) {
	cfg := vforge.load_config(path) or { fail(err, 1) }
	opts := cfg.to_options() or { fail(err, 1) }
	run_options(opts)
}

fn run_options(opts vforge.Options) {
	println('vforge: target=${opts.target.cmd} workers=${opts.workers} seed=${opts.seed} schedule=${opts.schedule}')
	summary := vforge.run(opts) or { fail(err, 1) }
	println('execs:           ${summary.execs}')
	println('execs/s:         ${summary.execs_per_second}')
	println('paths:           ${summary.paths}')
	println('divergences:     ${summary.divergences}')
	println('queue:           ${summary.pending}')
	println('crashes:         ${summary.crashes}')
	println('timeouts:        ${summary.timeouts}')
	println('exec errors:     ${summary.errors}')
	println('unique findings: ${summary.unique}')
	println('elapsed:         ${summary.elapsed_ms} ms')
	if opts.fail_on_finding && (summary.crashes > 0 || summary.divergences > 0 || summary.timeouts > 0) {
		exit(1)
	}
}

fn run_tmin(cli Cli) {
	path := cli.positionals[0]
	data := os.read_bytes(path) or { fail(err, 1) }
	target := vforge.Target{
		cmd:        cli.target
		args:       cli.target_args
		timeout_ms: cli.timeout_ms
	}
	small := vforge.minimize_crash(target, data) or { fail(err, 1) }
	out := path + '.min'
	os.write_bytes(out, small) or { fail(err, 1) }
	println('${data.len} -> ${small.len} bytes: ${out}')
}

fn run_cmin(cli Cli) {
	out := if cli.output == '' { './cmin-out' } else { cli.output }
	target := vforge.Target{
		cmd:        cli.target
		args:       cli.target_args
		timeout_ms: cli.timeout_ms
	}
	kept := vforge.cmin_corpus(target, cli.corpus, out, cli.map_size) or { fail(err, 1) }
	println('kept ${kept} corpus entries in ${out}')
}

fn run_report(cli Cli) {
	dir := if cli.report_dir == '' { './fuzz-out' } else { cli.report_dir }
	mut source := dir
	crash_dir := os.join_path(dir, 'crashes')
	if os.exists(crash_dir) {
		source = crash_dir
	}
	text := vforge.crash_report(source) or { fail(err, 1) }
	out := if cli.report_out == '' { 'vforge-report.md' } else { cli.report_out }
	os.write_file(out, text) or { fail(err, 1) }
	println('wrote ${out}')
}

fn run_gen(cli Cli) {
	text := os.read_file(cli.grammar) or { fail(err, 1) }
	g := vforge.parse_grammar(text) or { fail(err, 2) }
	out := if cli.output == '' { './seeds' } else { cli.output }
	os.mkdir_all(out) or { fail(err, 1) }
	mut rng := vforge.new_rng(cli.seed)
	count := if cli.count < 1 { 100 } else { cli.count }
	rule := if cli.grammar_rule == '' { 'start' } else { cli.grammar_rule }
	for i in 0 .. count {
		data := g.generate(mut rng, rule, cli.max_depth, cli.max_len) or { fail(err, 2) }
		path := os.join_path(out, 'gen-${i}.bin')
		os.write_bytes(path, data) or { fail(err, 1) }
	}
	println('generated ${count} inputs in ${out}')
}

fn print_usage() {
	println('vforge 0.1.0 - pure-V cross-platform fuzzing engine')
	println('')
	println('Usage:')
	println('  vforge fuzz --target <cmd> [options] [-- target args...]')
	println('  vforge tmin <file> --target <cmd> [-- target args...]')
	println('  vforge cmin --corpus <dir> --target <cmd> [options]')
	println('  vforge report [--dir <fuzz-out>] [--out <report.md>]')
	println('  vforge gen --grammar <file> [--output <dir>] [--count <n>]')
	println('  vforge run <config.json>')
	println('  vforge version')
	println('')
	println('Options:')
	println('  --seeds <dir>       seed corpus directory (default: ./seeds)')
	println('  --output <dir>      artifact directory (default: ./fuzz-out)')
	println('  --workers <n>       worker threads (default: 1)')
	println('  --iterations <n>    stop after n executions (default: unlimited)')
	println('  --timeout <ms>      per-execution timeout (default: 1000)')
	println('  --max-len <n>       maximum input length (default: 4096)')
	println('  --seed <n>          RNG seed (default: 0)')
	println('  --dict <file>       dictionary, one token per line')
	println('  --schedule <name>   fast|explore|exploit|rare|coe|lin|quad (default: rare)')
	println('  --map-size <n>      coverage bitmap size (default: 65536)')
	println('  --no-coverage       disable coverage feedback')
	println('  --diff <cmd>        reference target for differential fuzzing')
	println('  --quiet            disable the live progress line')
	println('  --fail-on-finding  exit 1 when crashes, hangs or divergences were found')
	println('')
	println('An argument equal to @@ is replaced by the input file path.')
	println('Without @@ the input is delivered on stdin.')
}
