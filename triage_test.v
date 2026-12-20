module vforge

fn test_minimize_input_preserves_predicate() {
	data := 'aaaaaaaaXYZbbbbbbbb'.bytes()
	small := minimize_input(data, fn (candidate []u8) bool {
		return candidate.bytestr().contains('XYZ')
	})
	assert small.bytestr().contains('XYZ')
	assert small.len == 3
}

fn test_minimize_input_never_breaks_the_predicate() {
	data := '0123456789'.bytes()
	small := minimize_input(data, fn (candidate []u8) bool {
		return candidate.len >= 4
	})
	assert small.len >= 4
	assert small.len < data.len
}

fn test_minimize_corpus_keeps_cover() {
	items := [
		CorpusItem{
			id:    0
			edges: [u32(1), 2]
		},
		CorpusItem{
			id:    1
			edges: [u32(2), 3]
		},
		CorpusItem{
			id:    2
			edges: [u32(1), 2, 3]
		},
	]
	chosen := minimize_corpus(items)
	assert chosen == [2]
}

fn test_minimize_corpus_needs_multiple_entries() {
	items := [
		CorpusItem{
			id:    0
			edges: [u32(1)]
		},
		CorpusItem{
			id:    1
			edges: [u32(2)]
		},
	]
	chosen := minimize_corpus(items)
	assert chosen.len == 2
	assert 0 in chosen
	assert 1 in chosen
}
