module vforge

import os

// CorpusItem is one corpus entry with the edge indexes it covers.
pub struct CorpusItem {
pub:
	id    int
	edges []u32
}

// minimize_input shrinks data while keep returns true. It removes chunks of
// decreasing size, so a crash or coverage predicate is preserved.
pub fn minimize_input(data []u8, keep fn (candidate []u8) bool) []u8 {
	mut best := data.clone()
	if best.len == 0 {
		return best
	}
	mut chunk := best.len / 2
	if chunk < 1 {
		chunk = 1
	}
	for chunk > 0 {
		mut i := 0
		for i < best.len {
			n := if i + chunk <= best.len { chunk } else { best.len - i }
			cand := splice_bytes(best, i, n, []u8{})
			if keep(cand) {
				best = cand.clone()
			} else {
				i += n
			}
		}
		chunk /= 2
	}
	return best
}

// minimize_corpus greedily keeps the entries that cover the most uncovered
// edges, returning the chosen ids. The result covers the same edges as the
// input whenever the input's entries cover them at all.
pub fn minimize_corpus(items []CorpusItem) []int {
	mut uncovered := map[u32]bool{}
	for it in items {
		for e in it.edges {
			uncovered[e] = true
		}
	}
	mut remaining := items.clone()
	mut chosen := []int{}
	for uncovered.len > 0 && remaining.len > 0 {
		mut best_idx := 0
		mut best_gain := 0
		for i, it in remaining {
			mut gain := 0
			for e in it.edges {
				if e in uncovered {
					gain++
				}
			}
			if gain > best_gain {
				best_gain = gain
				best_idx = i
			}
		}
		if best_gain == 0 {
			break
		}
		it := remaining[best_idx]
		chosen << it.id
		for e in it.edges {
			uncovered.delete(e)
		}
		remaining.delete(best_idx)
	}
	return chosen
}

// crash_report renders a findings directory as Markdown.
pub fn crash_report(crash_dir string) !string {
	mut out := '# vforge findings\n\n'
	if !os.exists(crash_dir) {
		return out + 'No findings directory at `${crash_dir}`.\n'
	}
	mut names := os.ls(crash_dir)!
	names.sort()
	mut count := 0
	for name in names {
		if !name.ends_with('.log') {
			continue
		}
		count++
		base := name[..name.len - 4]
		log := os.read_file(os.join_path(crash_dir, name))!
		out += '## ${base}\n\n'
		out += 'Input: `${base}.bin`\n\n'
		out += '```\n' + log.trim_space() + '\n```\n\n'
	}
	out += 'Total findings: ${count}\n'
	return out
}
