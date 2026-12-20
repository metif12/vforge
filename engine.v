module vforge

import os
import time

// Options configures one fuzzing run.
pub struct Options {
pub:
	target          Target
	seeds           string
	output          string = './fuzz-out'
	workers         int    = 1
	iterations      int
	max_len         int = 4096
	seed            u64
	dict            [][]u8
	map_size        int      = 65536
	schedule        Schedule = .rare
	coverage        bool     = true
	grammar         ?Grammar
	grammar_rule    string = 'start'
	diff_cmd        string
	progress        bool = true
	fail_on_finding bool
}

// Summary is the final state of a run.
pub struct Summary {
pub:
	execs            u64
	crashes          u64
	timeouts         u64
	errors           u64
	paths            u64
	divergences      u64
	pending          int
	unique           int
	execs_per_second f64
	elapsed_ms       i64
}

struct Shared {
mut:
	execs       u64
	tickets     u64
	crashes     u64
	timeouts    u64
	errors      u64
	paths       u64
	divergences u64
	finished    int
	stop        bool
	unique      map[string]bool
}

// RunOutcome is the result of executing one input through the target.
struct RunOutcome {
	crashed    bool
	timed_out  bool
	code       int
	new_edges  int
	fp         u64
	edges      int
	elapsed_ms i64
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
	corpus_dir := os.join_path(opts.output, 'corpus')
	os.mkdir_all(corpus_dir)!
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
		threads << spawn worker(id, opts, shared q, shared sh, crash_dir, cov_dir, corpus_dir)
	}
	for {
		mut finished := 0
		lock sh {
			finished = sh.finished
		}
		if finished >= opts.workers {
			break
		}
		if opts.progress {
			mut execs := u64(0)
			mut paths := u64(0)
			mut crashes := u64(0)
			lock sh {
				execs = sh.execs
				paths = sh.paths
				crashes = sh.crashes
			}
			mut pending := 0
			lock q {
				pending = q.len()
			}
			secs := int(time.since(start).milliseconds() / 1000)
			eps := if secs > 0 { int(f64(execs) / f64(secs)) } else { 0 }
			print('\r[${secs}s] execs=${execs} (${eps}/s) paths=${paths} queue=${pending} crashes=${crashes}   ')
		}
		time.sleep(1000 * time.millisecond)
	}
	if opts.progress {
		println('')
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
			divergences:      sh.divergences
			pending:          pending
			unique:           sh.unique.len
			execs_per_second: eps
			elapsed_ms:       elapsed.milliseconds()
		}
	}
	return summary
}

// is_divergence reports whether two runs of the same input disagree: one is
// abnormal, or both are normal with different exit codes.
fn is_divergence(main_res ExecResult, ref_res ExecResult) bool {
	if main_res.timed_out || ref_res.timed_out {
		return main_res.timed_out != ref_res.timed_out
	}
	return main_res.code != ref_res.code
}

fn execute_input(target Target, data []u8, tmp string, map_path string, crash_dir string,
	mut cov Coverage, shared sh Shared) RunOutcome {
	mut res := target.run(data, tmp) or {
		lock sh {
			sh.errors++
		}
		return RunOutcome{}
	}
	if res.timed_out {
		// A single slow spawn is not a hang: confirm before recording it.
		res = target.run(data, tmp) or { res }
	}
	mut harvest := Harvest{}
	if os.exists(map_path) {
		map_data := os.read_bytes(map_path) or { []u8{} }
		harvest = cov.harvest(map_data)
	}
	lock sh {
		sh.execs++
		if res.timed_out {
			sh.timeouts++
		} else if res.code != 0 {
			sh.crashes++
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
			save_finding(crash_dir, sig, data, res) or {}
		}
	}
	return RunOutcome{
		crashed:    res.code != 0
		timed_out:  res.timed_out
		code:       res.code
		new_edges:  harvest.new_edges
		fp:         harvest.fingerprint
		edges:      harvest.edges
		elapsed_ms: res.elapsed_ms
	}
}

fn worker(id int, opts Options, shared q Queue, shared sh Shared, crash_dir string, cov_dir string, corpus_dir string) {
	mut rng := new_rng(opts.seed + u64(id) * 0x9e3779b97f4a7c15)
	tmp := os.join_path(os.temp_dir(), 'vforge-${opts.seed}-${id}.input')
	map_path := os.join_path(cov_dir, '${opts.seed}-${id}.map')
	cmp_path := os.join_path(cov_dir, '${opts.seed}-${id}.cmp')
	defer {
		os.rm(tmp) or {}
		os.rm(map_path) or {}
		os.rm(cmp_path) or {}
	}
	mut env := map[string]string{}
	for k, v in opts.target.env {
		env[k] = v
	}
	env['VF_MAP_PATH'] = map_path
	env['VF_MAP_SIZE'] = opts.map_size.str()
	env['VF_CMP_PATH'] = cmp_path
	target := Target{
		cmd:        opts.target.cmd
		args:       opts.target.args
		timeout_ms: opts.target.timeout_ms
		env:        env
	}
	mut cov := new_coverage(opts.map_size)
	mut dict := [][]u8{cap: opts.dict.len + 64}
	for d in opts.dict {
		dict << d
	}
	mut m := Mutator{
		max_len:      opts.max_len
		dict:         dict
		grammar:      opts.grammar
		grammar_rule: opts.grammar_rule
	}
	mut cmplog := new_cmp_log()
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
		os.rm(map_path) or {}
		os.rm(cmp_path) or {}
		mutated := m.mutate(mut rng, entry.data, entry.data)
		out := execute_input(target, mutated, tmp, map_path, crash_dir, mut cov, shared sh)
		avg_ms = avg_ms * 0.9 + f64(out.elapsed_ms) * 0.1
		if out.new_edges > 0 {
			mut added := false
			lock q {
				added = q.add(mutated, out.fp, out.edges, entry.depth + 1, entry.id)
			}
			if added {
				lock sh {
					sh.paths++
				}
				save_corpus(corpus_dir, mutated)
			}
		}
		// Redqueen-lite: when this input is interesting, chase comparison
		// pairs depth-first with a bounded exec budget.
		if os.exists(cmp_path) && (out.new_edges > 0 || entry.boost > 1.0) {
			cmp_data := os.read_bytes(cmp_path) or { []u8{} }
			before_tokens := cmplog.tokens.len
			cmplog.ingest(cmp_data)
			for i in before_tokens .. cmplog.tokens.len {
				m.dict << cmplog.tokens[i]
			}
			pairs := parse_cmp_pairs(cmp_data)
			mut budget := CmpBudget{
				left: 64
			}
			cmp_stage(target, pairs, mutated, tmp, map_path, cmp_path, crash_dir, corpus_dir,
				mut cov, shared q, shared sh, entry.depth + 1, entry.id, mut budget)
		}
		if opts.diff_cmd != '' {
			ref := Target{
				cmd:        opts.diff_cmd
				args:       opts.target.args
				timeout_ms: opts.target.timeout_ms
			}
			ref_res := ref.run(mutated, tmp) or { ExecResult{} }
			main_res := ExecResult{
				code:      out.code
				timed_out: out.timed_out
			}
			if is_divergence(main_res, ref_res) {
				key := '${signature(main_res)}-${signature(ref_res)}'
				mut first := false
				lock sh {
					sh.divergences++
					if key !in sh.unique {
						sh.unique[key] = true
						first = true
					}
				}
				if first {
					div_dir := os.join_path(os.dir(crash_dir), 'divergences')
					save_divergence(div_dir, key, mutated, main_res, ref_res) or {}
				}
			}
		}
		lock q {
			q.bump(entry.id)
		}
	}
	lock sh {
		sh.finished++
	}
}

// cmp_candidates replaces one side of a comparison with the other at every
// occurrence in data, up to limit candidates.
fn cmp_candidates(data []u8, pair CmpPair, limit int) [][]u8 {
	mut out := [][]u8{}
	if limit <= 0 || pair.a.len == 0 || pair.a.len != pair.b.len {
		return out
	}
	for off in find_occurrences(data, pair.b, 4) {
		out << splice_bytes(data, off, pair.b.len, pair.a)
		if out.len >= limit {
			return out
		}
	}
	for off in find_occurrences(data, pair.a, 4) {
		out << splice_bytes(data, off, pair.a.len, pair.b)
		if out.len >= limit {
			return out
		}
	}
	return out
}

// CmpBudget bounds how many extra target executions a cmp stage may run.
struct CmpBudget {
mut:
	left int
}

// CmpNode is one frontier item of the cmp stage.
struct CmpNode {
	data  []u8
	pairs []CmpPair
}

// cmp_stage chases comparison-derived inputs breadth-first, so the shortest
// chain to a solved comparison wins. It runs at most budget.left target
// executions and never holds a lock while executing.
fn cmp_stage(target Target, pairs []CmpPair, base []u8, tmp string, map_path string,
	cmp_path string, crash_dir string, corpus_dir string, mut cov Coverage, shared q Queue, shared sh Shared,
	depth u32, parent u32, mut budget CmpBudget) {
	mut frontier := []CmpNode{}
	frontier << CmpNode{
		data:  base
		pairs: pairs
	}
	for _ in 0 .. 4 {
		if budget.left <= 0 || frontier.len == 0 {
			return
		}
		mut next := []CmpNode{}
		mut level_execs := 0
		mut level_full := false
		for node in frontier {
			if level_full {
				break
			}
			for pair in node.pairs {
				if level_full {
					break
				}
				for cand in cmp_candidates(node.data, pair, 2) {
					if os.getenv('VFORGE_DEBUG') != '' {
						eprintln('cmp pair a=${pair.a} b=${pair.b} cand=${cand}')
					}
					if budget.left <= 0 {
						return
					}
					if level_execs >= 8 || next.len >= 24 {
						level_full = true
						break
					}
					os.rm(map_path) or {}
					os.rm(cmp_path) or {}
					out := execute_input(target, cand, tmp, map_path, crash_dir, mut cov,
						shared sh)
					budget.left--
					level_execs++
					if out.crashed || out.timed_out {
						return
					}
					if out.new_edges > 0 {
						mut added := false
						lock q {
							added = q.add(cand, out.fp, out.edges, depth, parent)
						}
						if added {
							lock sh {
								sh.paths++
							}
							save_corpus(corpus_dir, cand)
						}
					}
					if !os.exists(cmp_path) {
						continue
					}
					next_data := os.read_bytes(cmp_path) or { []u8{} }
					next_pairs := parse_cmp_pairs(next_data)
					if next_pairs.len > 0 {
						next << CmpNode{
							data:  cand
							pairs: next_pairs
						}
					}
				}
			}
		}
		frontier = next.clone()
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

fn save_corpus(dir string, data []u8) {
	name := hash_bytes(data).str() + '.bin'
	os.write_bytes(os.join_path(dir, name), data) or {}
}

fn save_finding(dir string, sig string, input []u8, res ExecResult) ! {
	base := os.join_path(dir, sig)
	os.write_bytes(base + '.bin', input)!
	mut log := 'exit_code=${res.code}\ntimed_out=${res.timed_out}\nelapsed_ms=${res.elapsed_ms}\n'
	log += 'stdout:\n${res.stdout}\nstderr:\n${res.stderr}\n'
	os.write_file(base + '.log', log)!
}

fn save_divergence(dir string, key string, input []u8, main_res ExecResult, ref_res ExecResult) ! {
	os.mkdir_all(dir)!
	base := os.join_path(dir, key)
	os.write_bytes(base + '.bin', input)!
	mut log := 'main: code=${main_res.code} timed_out=${main_res.timed_out}\n'
	log += 'main stdout:\n${main_res.stdout}\nmain stderr:\n${main_res.stderr}\n'
	log += 'ref: code=${ref_res.code} timed_out=${ref_res.timed_out}\n'
	log += 'ref stdout:\n${ref_res.stdout}\nref stderr:\n${ref_res.stderr}\n'
	os.write_file(base + '.log', log)!
}
