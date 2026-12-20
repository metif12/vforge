module vforge

fn test_parse_and_generate_simple() {
	g := parse_grammar('start = "a" | "b" ;') or { panic(err) }
	mut rng := new_rng(1)
	for _ in 0 .. 50 {
		out := g.generate(mut rng, 'start', 8, 100) or { panic(err) }
		assert out.len == 1
		assert out[0] == `a` || out[0] == `b`
	}
}

fn test_parse_ebnf_constructs() {
	g := parse_grammar('start = [ "x" ] { digit } "!" ; digit = "0" | "1" ;') or { panic(err) }
	mut rng := new_rng(2)
	out := g.generate(mut rng, 'start', 8, 100) or { panic(err) }
	assert out.len > 0
	assert out[out.len - 1] == `!`
}

fn test_recursive_grammar_terminates_and_respects_max_len() {
	g := parse_grammar('start = "(" [ start ] ")" ;') or { panic(err) }
	mut rng := new_rng(3)
	for _ in 0 .. 20 {
		out := g.generate(mut rng, 'start', 6, 64) or { panic(err) }
		assert out.len <= 64
	}
}

fn test_grammar_rejects_bad_syntax() {
	mut failed := false
	parse_grammar('start = ;') or { failed = true }
	assert failed
}

fn test_grammar_unknown_rule() {
	g := parse_grammar('start = "a" ;') or { panic(err) }
	mut rng := new_rng(4)
	mut failed := false
	g.generate(mut rng, 'missing', 8, 64) or { failed = true }
	assert failed
}
