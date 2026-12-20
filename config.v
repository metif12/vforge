module vforge

import json2
import os

// Config is the on-disk JSON form of a run.
pub struct Config {
pub mut:
	target     []string
	seeds      string = './seeds'
	output     string = './fuzz-out'
	workers    int    = 1
	iterations int
	timeout_ms int = 1000
	max_len    int = 4096
	seed       u64
	dict       string
	schedule   string = 'rare'
	map_size   int    = 65536
}

// parse_config decodes JSON and fills in defaults for missing values.
pub fn parse_config(text string) !Config {
	mut c := json2.decode[Config](text)!
	if c.workers < 1 {
		c.workers = 1
	}
	if c.timeout_ms < 1 {
		c.timeout_ms = 1000
	}
	if c.max_len < 1 {
		c.max_len = 4096
	}
	if c.map_size < 1 {
		c.map_size = 65536
	}
	if c.seeds == '' {
		c.seeds = './seeds'
	}
	if c.output == '' {
		c.output = './fuzz-out'
	}
	if c.schedule == '' {
		c.schedule = 'rare'
	}
	return c
}

// load_config reads a JSON config from disk.
pub fn load_config(path string) !Config {
	text := os.read_file(path)!
	return parse_config(text)
}

// to_options turns a config into engine options.
pub fn (c Config) to_options() !Options {
	if c.target.len == 0 {
		return error('config target is empty')
	}
	sch := parse_schedule(c.schedule) or { return error('unknown schedule: ${c.schedule}') }
	dict := load_dict(c.dict)!
	return Options{
		target:     Target{
			cmd:        c.target[0]
			args:       c.target[1..]
			timeout_ms: c.timeout_ms
		}
		seeds:      c.seeds
		output:     c.output
		workers:    c.workers
		iterations: c.iterations
		max_len:    c.max_len
		seed:       c.seed
		dict:       dict
		schedule:   sch
		map_size:   c.map_size
		coverage:   true
	}
}

// load_dict reads one mutation token per line. Blank lines and # comments are
// skipped.
pub fn load_dict(path string) ![][]u8 {
	if path == '' {
		return [][]u8{}
	}
	text := os.read_file(path)!
	return parse_dict(text)
}

// parse_dict is the pure part of dictionary loading, kept testable.
pub fn parse_dict(text string) [][]u8 {
	mut tokens := [][]u8{}
	for line in text.split_into_lines() {
		t := line.trim_space()
		if t == '' || t.starts_with('#') {
			continue
		}
		tokens << t.bytes()
	}
	return tokens
}
