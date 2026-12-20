module vforge

// Rng is a small deterministic PRNG (splitmix64) so each worker's mutation
// stream is reproducible from a single seed.
pub struct Rng {
mut:
	state u64
}

// new_rng starts a deterministic mutation stream.
pub fn new_rng(seed u64) Rng {
	return Rng{
		state: seed
	}
}

// next_u64 returns the next value in the stream.
pub fn (mut r Rng) next_u64() u64 {
	r.state += 0x9e3779b97f4a7c15
	mut z := r.state
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9
	z = (z ^ (z >> 27)) * 0x94d049bb133111eb
	return z ^ (z >> 31)
}

// below returns a value in [0, n), or 0 when n is not positive.
pub fn (mut r Rng) below(n int) int {
	if n <= 0 {
		return 0
	}
	return int(r.next_u64() % u64(n))
}

// byte returns a random byte.
pub fn (mut r Rng) byte() u8 {
	return u8(r.next_u64() & 0xff)
}

// Mutator applies stacked havoc mutations to a seed input. dict grows at
// runtime from CmpLog feedback.
pub struct Mutator {
pub mut:
	max_len        int
	dict           [][]u8
	grammar        ?Grammar
	grammar_rule   string = 'start'
	grammar_chance int    = 8
}

// mutate returns a mutated copy of input. splice is an optional second corpus
// entry used for splicing.
pub fn (m &Mutator) mutate(mut rng Rng, input []u8, splice []u8) []u8 {
	if m.grammar_chance > 0 {
		if g := m.grammar {
			if rng.below(100) < m.grammar_chance {
				generated := g.generate(mut rng, m.grammar_rule, 16, m.max_len) or { []u8{} }
				if generated.len > 0 {
					return generated
				}
			}
		}
	}
	mut data := input.clone()
	if data.len == 0 {
		data << rng.byte()
	}
	ops := 1 + rng.below(8)
	for _ in 0 .. ops {
		match rng.below(12) {
			0 { flip_bit(mut rng, mut data) }
			1 { set_byte(mut rng, mut data) }
			2 { arith_byte(mut rng, mut data) }
			3 { interesting_byte(mut rng, mut data) }
			4 { fill_block(mut rng, mut data) }
			5 { dict_overwrite(mut rng, mut data, m.dict) }
			6 { data = insert_block(mut rng, data, splice) }
			7 { data = insert_block(mut rng, data, data) }
			8 { data = delete_block(mut rng, data) }
			9 { data = duplicate_block(mut rng, data) }
			10 { data = splice_in(mut rng, data, splice) }
			11 { data = dict_insert(mut rng, data, m.dict) }
			else {}
		}
		if m.max_len > 0 && data.len > m.max_len {
			data = data[..m.max_len]
		}
		if data.len == 0 {
			data << rng.byte()
		}
	}
	return data
}

fn flip_bit(mut rng Rng, mut data []u8) {
	if data.len == 0 {
		return
	}
	idx := rng.below(data.len)
	data[idx] ^= u8(1 << rng.below(8))
}

fn set_byte(mut rng Rng, mut data []u8) {
	if data.len == 0 {
		return
	}
	data[rng.below(data.len)] = rng.byte()
}

fn arith_byte(mut rng Rng, mut data []u8) {
	if data.len == 0 {
		return
	}
	idx := rng.below(data.len)
	delta := 1 + rng.below(35)
	mut val := int(data[idx])
	if rng.below(2) == 0 {
		val += delta
	} else {
		val -= delta
	}
	data[idx] = u8(val & 0xff)
}

fn interesting_byte(mut rng Rng, mut data []u8) {
	if data.len == 0 {
		return
	}
	values := [u8(0), 1, 0x7f, 0x80, 0xff, 0x0a, 0x0d, 0x20, 0x09]
	data[rng.below(data.len)] = values[rng.below(values.len)]
}

fn fill_block(mut rng Rng, mut data []u8) {
	if data.len == 0 {
		return
	}
	start := rng.below(data.len)
	avail := data.len - start
	limit := if avail < 16 { avail } else { 16 }
	n := 1 + rng.below(limit)
	for i in 0 .. n {
		data[start + i] = rng.byte()
	}
}

fn dict_overwrite(mut rng Rng, mut data []u8, dict [][]u8) {
	if data.len == 0 || dict.len == 0 {
		return
	}
	token := dict[rng.below(dict.len)]
	if token.len == 0 {
		return
	}
	at := rng.below(data.len)
	n := if data.len - at < token.len { data.len - at } else { token.len }
	for i in 0 .. n {
		data[at + i] = token[i]
	}
}

fn dict_insert(mut rng Rng, data []u8, dict [][]u8) []u8 {
	if dict.len == 0 {
		return data
	}
	token := dict[rng.below(dict.len)]
	return insert_block(mut rng, data, token)
}

fn insert_block(mut rng Rng, data []u8, source []u8) []u8 {
	if source.len == 0 {
		return data
	}
	from := rng.below(source.len)
	avail := source.len - from
	limit := if avail < 32 { avail } else { 32 }
	n := 1 + rng.below(limit)
	at := rng.below(data.len + 1)
	mut out := []u8{cap: data.len + n}
	out << data[..at]
	out << source[from..from + n]
	out << data[at..]
	return out
}

fn delete_block(mut rng Rng, data []u8) []u8 {
	if data.len <= 1 {
		return data
	}
	start := rng.below(data.len)
	avail := data.len - start
	limit := if avail < 16 { avail } else { 16 }
	n := 1 + rng.below(limit)
	mut out := []u8{cap: data.len - n}
	out << data[..start]
	out << data[start + n..]
	return out
}

fn duplicate_block(mut rng Rng, data []u8) []u8 {
	if data.len == 0 {
		return data
	}
	start := rng.below(data.len)
	avail := data.len - start
	limit := if avail < 16 { avail } else { 16 }
	n := 1 + rng.below(limit)
	chunk := data[start..start + n]
	at := rng.below(data.len + 1)
	mut out := []u8{cap: data.len + n}
	out << data[..at]
	out << chunk
	out << data[at..]
	return out
}

fn splice_in(mut rng Rng, data []u8, other []u8) []u8 {
	if other.len == 0 {
		return data
	}
	cut_a := rng.below(data.len + 1)
	cut_b := rng.below(other.len + 1)
	mut out := []u8{cap: cut_a + other.len - cut_b}
	out << data[..cut_a]
	out << other[cut_b..]
	return out
}
