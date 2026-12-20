module vforge

fn test_rng_is_deterministic() {
	mut a := new_rng(42)
	mut b := new_rng(42)
	for _ in 0 .. 100 {
		assert a.next_u64() == b.next_u64()
	}
}

fn test_rng_streams_differ_by_seed() {
	mut a := new_rng(1)
	mut b := new_rng(2)
	mut same := 0
	for _ in 0 .. 32 {
		if a.next_u64() == b.next_u64() {
			same++
		}
	}
	assert same == 0
}

fn test_mutation_respects_max_len() {
	mut rng := new_rng(7)
	m := Mutator{
		max_len: 32
	}
	input := []u8{len: 64, init: u8(65)}
	splice := []u8{len: 10, init: u8(66)}
	for _ in 0 .. 100 {
		out := m.mutate(mut rng, input, splice)
		assert out.len <= 32
		assert out.len > 0
	}
}

fn test_mutation_is_deterministic() {
	input := []u8{len: 16, init: u8(120)}
	m := Mutator{
		max_len: 64
	}
	mut a := new_rng(99)
	mut b := new_rng(99)
	for _ in 0 .. 20 {
		assert m.mutate(mut a, input, []u8{}) == m.mutate(mut b, input, []u8{})
	}
}

fn test_signature_normalizes_addresses_and_numbers() {
	a := ExecResult{
		code:   1
		stderr: 'panic: bad value at 0x0000dead (12)'
	}
	b := ExecResult{
		code:   1
		stderr: 'panic: bad value at 0x0000beef (99)'
	}
	assert signature(a) == signature(b)
}

fn test_signature_includes_exit_code() {
	a := ExecResult{
		code:   1
		stderr: 'boom'
	}
	b := ExecResult{
		code:   2
		stderr: 'boom'
	}
	assert signature(a) != signature(b)
}

fn test_timeout_signature() {
	assert signature(ExecResult{
		timed_out: true
	}) == 'timeout'
}
