module vforge

import os
import time

// Options configures one fuzzing run.
pub struct Options {
pub:
	target     Target
	seeds      string
	output     string = './fuzz-out'
	workers    int    = 1
	iterations int
	max_len    int = 4096
	seed       u64
	dict       [][]u8
	map_size   int      = 65536
	schedule   Schedule = .rare
	coverage   bool     = true
}

// Summary is the final state of a run.
pub struct Summary {
pub:
	execs            u64
	crashes          u64
	timeouts         u64
	errors           u64
	paths            u64
	pending          int
	unique           int
	execs_per_second f64
	elapsed_ms       i64
}

struct Shared {
mut:
	execs    u64
	tickets  u64
	crashes  u64
	timeouts u64
	errors   u64
	paths    u64
	stop     bool
	unique   map[string]bool
}

// run executes the fuzzing campaign until the iteration budget is spent.
pub fn run(opts Options) !Summary {
	if opts.workers < 1 {
		return error('workers must be at least 1')
	}
	if opts.target.cmd == '' {
		return error('target command is required')
	}
	if opts.max_len < 1 {
		return error('max-len must be at least 1')
	}
	if opts.map_size < 1 {
		return error('map-size must be at least 1')
	}
	os.mkdir_all(opts.output)!
	crash_dir := os.join_path(opts.output, 'crashes')
	os.mkdir_all(crash_dir)!
	cov_dir := os.join_path(opts.output, 'coverage')
	os.mkdir_all(cov_dir)!
	entries := load_corpus(opts.seeds)!
	shared q := Queue{
		seen: map[string]bool{}
	}
	lock q {
		for e in entries {
			q.add(e, 0, 0, 0, 0)
		}
	}
	shared sh := Shared{
		unique: map[string]bool{}
	}
	start := time.now()
	mut threads := []thread{}
	for id in 0 .. opts.workers {
		threads << spawn worker(id, opts, shared q, shared sh, crash_dir, cov_dir)
	}
	threads.wait()
	elapsed := time.since(start)
	mut pending := 0
	lock q {
		pending = q.len()
	}
	mut eps := f64(0)
	mut summary := Summary{}
	lock sh {
		if elapsed.milliseconds() > 0 {
			eps = f64(sh.execs) / (f64(elapsed.milliseconds()) / 1000.0)
		}
		summary = Summary{
			execs:            sh.execs
			crashes:          sh.crashes
			timeouts:         sh.timeouts
			errors:           sh.errors
			paths:            sh.paths
			pending:          pending
			unique:           sh.unique.len
			execs_per_second: eps
			elapsed_ms:       elapsed.milliseconds()
		}
	}
	return summary
}

fn worker(id int, opts Options, shared q Queue, shared sh Shared, crash_dir string, cov_dir string) {
	mut rng := new_rng(opts.seed + u64(id) * 0x9e3779b97f4a7c15)
	tmp := os.join_path(os.temp_dir(), 'vforge-${opts.seed}-${id}.input')
	map_path := os.join_path(cov_dir, '${opts.seed}-${id}.map')
	defer {
		os.rm(tmp) or {}
		os.rm(map_path) or {}
	}
	mut env := map[string]string{}
	for k, v in opts.target.env {
		env[k] = v
	}
	env['VF_MAP_PATH'] = map_path
	env['VF_MAP_SIZE'] = opts.map_size.str()
	target := Target{
		cmd:        opts.target.cmd
		args:       opts.target.args
		timeout_ms: opts.target.timeout_ms
		env:        env
	}
	mut cov := new_coverage(opts.map_size)
	m := Mutator{
		max_len: opts.max_len
		dict:    opts.dict
	}
	mut avg_ms := 1.0
	for {
		mut stop := false
		lock sh {
			if sh.stop {
				stop = true
			} else {
				ticket := sh.tickets
				sh.tickets++
				if opts.iterations > 0 && ticket >= u64(opts.iterations) {
					sh.stop = true
					stop = true
				}
			}
		}
		if stop {
			break
		}
		mut entry := QueueEntry{}
		lock q {
			entry = q.pick(mut rng, opts.schedule, avg_ms)
		}
		if opts.coverage {
			os.rm(map_path) or {}
		}
		mutated := m.mutate(mut rng, entry.data, entry.data)
		res := target.run(mutated, tmp) or {
			lock sh {
				sh.errors++
			}
			continue
		}
		avg_ms = avg_ms * 0.9 + f64(res.elapsed_ms) * 0.1
		mut harvest := Harvest{}
		if opts.coverage && os.exists(map_path) {
			data := os.read_bytes(map_path) or { []u8{} }
			harvest = cov.harvest(data)
		}
		lock sh {
			sh.execs++
			if res.timed_out {
				sh.timeouts++
			} else if res.code != 0 {
				sh.crashes++
			}
		}
		if harvest.new_edges > 0 {
			mut added := false
			lock q {
				added = q.add(mutated, harvest.fingerprint, harvest.edges, entry.depth + 1,
					entry.id)
			}
			if added {
				lock sh {
					sh.paths++
				}
			}
		}
		if res.timed_out || res.code != 0 {
			sig := signature(res)
			mut first := false
			lock sh {
				if sig !in sh.unique {
					sh.unique[sig] = true
					first = true
				}
			}
			if first {
				save_finding(crash_dir, sig, mutated, res) or {}
			}
		}
		lock q {
			q.bump(entry.id)
		}
	}
}

fn load_corpus(dir string) ![][]u8 {
	mut entries := [][]u8{}
	if dir != '' {
		if !os.exists(dir) {
			return error('seed corpus not found: ${dir}')
		}
		mut names := os.ls(dir)!
		names.sort()
		for name in names {
			path := os.join_path(dir, name)
			if !os.is_file(path) {
				continue
			}
			data := os.read_bytes(path)!
			if data.len > 0 {
				entries << data
			}
		}
	}
	if entries.len == 0 {
		entries << []u8{}
	}
	return entries
}

fn signature(res ExecResult) string {
	if res.timed_out {
		return 'timeout'
	}
	mut basis := 'code=${res.code}'
	mut has_line := false
	for line in res.stderr.split_into_lines() {
		t := line.trim_space()
		if t == '' {
			continue
		}
		basis += '|' + normalize_line(t)
		has_line = true
		if basis.len > 400 {
			break
		}
	}
	if !has_line {
		basis += '|' + normalize_line(res.stdout)
	}
	return '${res.code}-${fnv1a(basis)}'
}

fn normalize_line(line string) string {
	mut out := []u8{cap: line.len}
	mut i := 0
	for i < line.len {
		c := line[i]
		if c == `0` && i + 1 < line.len && (line[i + 1] == `x` || line[i + 1] == `X`) {
			out << `0`
			out << `x`
			i += 2
			for i < line.len && is_hex_digit(line[i]) {
				i++
			}
			continue
		}
		if c >= `0` && c <= `9` {
			out << `#`
			for i < line.len && line[i] >= `0` && line[i] <= `9` {
				i++
			}
			continue
		}
		out << c
		i++
	}
	return out.bytestr()
}

fn is_hex_digit(c u8) bool {
	return (c >= `0` && c <= `9`) || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`)
}

fn fnv1a(s string) u64 {
	mut h := u64(0xcbf29ce484222325)
	for c in s.bytes() {
		h ^= u64(c)
		h *= 0x100000001b3
	}
	return h
}

fn save_finding(dir string, sig string, input []u8, res ExecResult) ! {
	base := os.join_path(dir, sig)
	os.write_bytes(base + '.bin', input)!
	mut log := 'exit_code=${res.code}\ntimed_out=${res.timed_out}\nelapsed_ms=${res.elapsed_ms}\n'
	log += 'stdout:\n${res.stdout}\nstderr:\n${res.stderr}\n'
	os.write_file(base + '.log', log)!
}
