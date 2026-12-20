module vforge

import os
import time

// Target describes how to launch the program under test.
pub struct Target {
pub:
	cmd        string
	args       []string
	timeout_ms int = 1000
	env        map[string]string
}

// ExecResult is one execution of the target on one input.
pub struct ExecResult {
pub:
	code       int
	timed_out  bool
	elapsed_ms i64
	stdout     string
	stderr     string
}

// run executes the target once with input. The input is written to tmp_path
// and delivered either through a file argument (@@) or stdin.
pub fn (t Target) run(input []u8, tmp_path string) !ExecResult {
	os.write_bytes(tmp_path, input)!
	mut uses_file := false
	for a in t.args {
		if a == '@@' {
			uses_file = true
		}
	}
	mut args := []string{cap: t.args.len}
	for a in t.args {
		arg := if a == '@@' { tmp_path } else { a }
		args << arg
	}
	mut p := os.new_process(t.cmd)
	if args.len > 0 {
		p.set_args(args)
	}
	if t.env.len > 0 {
		p.set_environment(t.env)
	}
	p.set_redirect_stdio()
	if !uses_file {
		p.set_stdin_path(tmp_path)
	}
	start := time.now()
	p.run()
	for p.is_alive() && time.since(start).milliseconds() < i64(t.timeout_ms) {
		time.sleep(1 * time.millisecond)
	}
	mut timed_out := false
	if p.is_alive() {
		timed_out = true
		p.signal_kill()
	}
	p.wait()
	stdout := p.stdout_slurp()
	stderr := p.stderr_slurp()
	code := p.code
	p.close()
	return ExecResult{
		code:       code
		timed_out:  timed_out
		elapsed_ms: time.since(start).milliseconds()
		stdout:     stdout
		stderr:     stderr
	}
}
