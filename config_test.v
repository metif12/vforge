module vforge

fn test_parse_config_defaults_and_fields() {
	cfg := parse_config('{"target": ["/bin/echo", "@@"], "workers": 3}') or { panic(err) }
	assert cfg.target == ['/bin/echo', '@@']
	assert cfg.workers == 3
	assert cfg.timeout_ms == 1000
	assert cfg.max_len == 4096
	assert cfg.map_size == 65536
	assert cfg.schedule == 'rare'
}

fn test_config_to_options() {
	cfg := parse_config('{"target": ["/bin/echo", "@@"], "schedule": "fast"}') or { panic(err) }
	opts := cfg.to_options() or { panic(err) }
	assert opts.target.cmd == '/bin/echo'
	assert opts.target.args == ['@@']
	assert opts.schedule == Schedule.fast
	assert opts.coverage
}

fn test_config_rejects_empty_target() {
	cfg := parse_config('{}') or { panic(err) }
	mut rejected := false
	cfg.to_options() or { rejected = true }
	assert rejected
}

fn test_parse_dict_skips_comments() {
	tokens := parse_dict('# comment\nabc\n\n42\n')
	assert tokens.len == 2
	assert tokens[0] == 'abc'.bytes()
	assert tokens[1] == '42'.bytes()
}
