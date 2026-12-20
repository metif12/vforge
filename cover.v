module vforge

// Harvest is what one execution contributed to coverage.
pub struct Harvest {
pub:
	edges       int
	new_edges   int
	fingerprint u64
}

// Coverage tracks edge coverage for one worker. Each worker keeps its own
// bitmap, so workers never contend on the hot path.
pub struct Coverage {
pub mut:
	map_size int
	raw      []u8
	virgin   []u8
	hits     []u32
	total    u64
}

// new_coverage allocates a coverage tracker for a bitmap of map_size bytes.
pub fn new_coverage(map_size int) Coverage {
	size := if map_size < 1 { 1 } else { map_size }
	return Coverage{
		map_size: size
		raw:      []u8{len: size}
		virgin:   []u8{len: size}
		hits:     []u32{len: size}
	}
}

fn count_class(n u8) u8 {
	if n == 0 {
		return 0
	}
	if n == 1 {
		return 1
	}
	if n == 2 {
		return 2
	}
	if n <= 3 {
		return 3
	}
	if n <= 7 {
		return 4
	}
	if n <= 15 {
		return 5
	}
	if n <= 31 {
		return 6
	}
	if n <= 127 {
		return 7
	}
	return 8
}

// harvest folds one raw coverage bitmap into the worker's state and reports
// how many edges were new.
pub fn (mut c Coverage) harvest(data []u8) Harvest {
	for i in 0 .. c.map_size {
		c.raw[i] = if i < data.len { data[i] } else { 0 }
	}
	mut edges := 0
	mut new_edges := 0
	mut fp := u64(0xcbf29ce484222325)
	for i in 0 .. c.map_size {
		cl := count_class(c.raw[i])
		if cl == 0 {
			continue
		}
		edges++
		fp ^= u64(i) + 1
		fp *= 0x100000001b3
		fp ^= u64(cl)
		fp *= 0x100000001b3
		if c.virgin[i] == 0 {
			c.virgin[i] = 1
			new_edges++
		}
		if c.hits[i] < 1000000 {
			c.hits[i]++
		}
	}
	c.total += u64(new_edges)
	return Harvest{
		edges:       edges
		new_edges:   new_edges
		fingerprint: fp
	}
}

// edge_indices returns the nonzero edge indexes of the last harvest.
pub fn (c &Coverage) edge_indices() []u32 {
	mut out := []u32{cap: 1024}
	for i in 0 .. c.map_size {
		if c.raw[i] != 0 {
			out << u32(i)
		}
	}
	return out
}

// hash_bytes is an FNV-1a hash of a byte slice, used for corpus dedup.
pub fn hash_bytes(data []u8) u64 {
	mut h := u64(0xcbf29ce484222325)
	for b in data {
		h ^= u64(b)
		h *= 0x100000001b3
	}
	return h
}
