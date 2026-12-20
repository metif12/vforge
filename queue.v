module vforge

// QueueEntry is one input kept for further mutation.
pub struct QueueEntry {
pub mut:
	id       u32
	data     []u8
	edges    int
	fp       u64
	depth    u32
	parent   u32
	hits     u32
	boost    f64 = 1.0
	unstable bool
}

// Queue is the corpus of interesting inputs. It is shared between workers
// and guarded by a lock at every call site.
pub struct Queue {
pub mut:
	entries     []QueueEntry
	seen        map[string]bool
	max_entries int = 8192
}

// add stores a new input unless its content was already queued.
pub fn (mut q Queue) add(data []u8, fp u64, edges int, depth u32, parent u32) bool {
	return q.add_with(data, fp, edges, depth, parent, 1.0)
}

// add_with is add with an energy boost for entries that deserve a fast try,
// such as Redqueen candidates.
pub fn (mut q Queue) add_with(data []u8, fp u64, edges int, depth u32, parent u32, boost f64) bool {
	key := hash_bytes(data).str()
	if key in q.seen {
		return false
	}
	if q.entries.len >= q.max_entries {
		return false
	}
	q.seen[key] = true
	q.entries << QueueEntry{
		id:     u32(q.entries.len)
		data:   data.clone()
		fp:     fp
		edges:  edges
		depth:  depth
		parent: parent
		boost:  boost
	}
	return true
}

// pick chooses an entry with probability proportional to its energy.
pub fn (mut q Queue) pick(mut rng Rng, sch Schedule, avg_ms f64) QueueEntry {
	if q.entries.len == 0 {
		return QueueEntry{
			data: []u8{}
		}
	}
	mut total := f64(0)
	for e in q.entries {
		total += energy(sch, e, avg_ms)
	}
	if total <= 0.0 {
		return q.entries[rng.below(q.entries.len)]
	}
	mut r := (f64(rng.below(1000000)) / 1000000.0) * total
	for e in q.entries {
		r -= energy(sch, e, avg_ms)
		if r <= 0.0 {
			return e
		}
	}
	return q.entries[q.entries.len - 1]
}

// bump records one more use of an entry, decaying its boost.
pub fn (mut q Queue) bump(id u32) {
	if id < u32(q.entries.len) {
		q.entries[id].hits++
		if q.entries[id].boost > 1.0 {
			q.entries[id].boost *= 0.8
		}
	}
}

// mark_unstable flags an entry whose coverage varies between runs.
pub fn (mut q Queue) mark_unstable(id u32) {
	if id < u32(q.entries.len) {
		q.entries[id].unstable = true
	}
}

// len returns the number of queued inputs.
pub fn (q &Queue) len() int {
	return q.entries.len
}
