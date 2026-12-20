module vforge

// CmpPair is one comparison observed by the target runtime: two byte
// sequences of the same width, in native memory order.
pub struct CmpPair {
pub:
	a []u8
	b []u8
}

// CmpLog collects comparison operands observed by the target runtime and
// turns them into mutation tokens and input-to-state replacement candidates.
pub struct CmpLog {
pub mut:
	tokens    [][]u8
	pairs     []CmpPair
	seen      map[string]bool
	pair_seen map[string]bool
	max       int = 4096
	max_pairs int = 8192
	max_len   int = 8
}

// new_cmp_log creates an empty comparison log.
pub fn new_cmp_log() CmpLog {
	return CmpLog{
		seen:      map[string]bool{}
		pair_seen: map[string]bool{}
	}
}

// add keeps a candidate token, rejecting duplicates, empty values and values
// longer than max_len.
pub fn (mut c CmpLog) add(bytes []u8) bool {
	if bytes.len == 0 || bytes.len > c.max_len {
		return false
	}
	if c.tokens.len >= c.max {
		return false
	}
	mut all_zero := true
	for b in bytes {
		if b != 0 {
			all_zero = false
			break
		}
	}
	if all_zero {
		return false
	}
	key := bytes.bytestr()
	if key in c.seen {
		return false
	}
	c.seen[key] = true
	c.tokens << bytes.clone()
	return true
}

// add_pair records one comparison for input-to-state replacement.
pub fn (mut c CmpLog) add_pair(a []u8, b []u8) bool {
	if a.len != b.len || a.len == 0 || a.len > c.max_len || c.pairs.len >= c.max_pairs {
		return false
	}
	if a == b {
		return false
	}
	key := a.bytestr() + b.bytestr()
	if key in c.pair_seen {
		return false
	}
	c.pair_seen[key] = true
	c.pairs << CmpPair{
		a: a.clone()
		b: b.clone()
	}
	return true
}

// ingest parses the runtime's comparison log. Each record is
// [width][a: width bytes][b: width bytes] in native memory order, so the byte
// sequences are exactly what would appear in an input. Returns how many new
// tokens were added.
pub fn (mut c CmpLog) ingest(data []u8) int {
	mut added := 0
	mut i := 0
	for i < data.len {
		width := int(data[i])
		i++
		if width != 1 && width != 2 && width != 4 && width != 8 {
			break
		}
		if i + width * 2 > data.len {
			break
		}
		a := data[i..i + width]
		b := data[i + width..i + 2 * width]
		i += width * 2
		if c.add(a) {
			added++
		}
		if c.add(b) {
			added++
		}
		c.add_pair(a, b)
	}
	return added
}

// parse_cmp_pairs extracts this run's comparison pairs for input-to-state
// replacement. Unlike CmpLog.pairs it is scoped to one execution, so the same
// pair can drive candidates again from a different input.
pub fn parse_cmp_pairs(data []u8) []CmpPair {
	mut pairs := []CmpPair{}
	mut seen := map[string]bool{}
	mut i := 0
	for i < data.len {
		width := int(data[i])
		i++
		if width != 1 && width != 2 && width != 4 && width != 8 {
			break
		}
		if i + width * 2 > data.len {
			break
		}
		a := data[i..i + width]
		b := data[i + width..i + 2 * width]
		i += width * 2
		if a == b {
			continue
		}
		key := a.bytestr() + b.bytestr()
		if key in seen {
			continue
		}
		seen[key] = true
		pairs << CmpPair{
			a: a.clone()
			b: b.clone()
		}
		if pairs.len >= 256 {
			break
		}
	}
	return pairs
}

// find_occurrences returns up to limit offsets where needle appears in data.
pub fn find_occurrences(data []u8, needle []u8, limit int) []int {
	mut out := []int{}
	if needle.len == 0 || data.len < needle.len || limit <= 0 {
		return out
	}
	for i in 0 .. data.len - needle.len + 1 {
		mut ok := true
		for j in 0 .. needle.len {
			if data[i + j] != needle[j] {
				ok = false
				break
			}
		}
		if ok {
			out << i
			if out.len >= limit {
				break
			}
		}
	}
	return out
}

// splice_bytes replaces remove bytes at at with insert.
pub fn splice_bytes(data []u8, at int, remove int, insert []u8) []u8 {
	end := at + remove
	mut out := []u8{cap: data.len - remove + insert.len}
	out << data[..at]
	out << insert
	if end < data.len {
		out << data[end..]
	}
	return out
}
