module vforge

fn test_cmp_log_extracts_tokens() {
	mut c := new_cmp_log()
	// two records of width 1: ('A','M') and ('B','C')
	data := [u8(1), 0x41, 0x4d, 1, 0x42, 0x43]
	added := c.ingest(data)
	assert added == 4
	assert c.tokens.len == 4
}

fn test_cmp_log_dedups_tokens() {
	mut c := new_cmp_log()
	_ := c.ingest([u8(1), 0x41, 0x4d])
	added := c.ingest([u8(1), 0x41, 0x4d])
	assert added == 0
	assert c.tokens.len == 2
	assert c.pairs.len == 1
}

fn test_cmp_log_ignores_truncated_records() {
	mut c := new_cmp_log()
	added := c.ingest([u8(4), 1, 2, 3])
	assert added == 0
	assert c.tokens.len == 0
}

fn test_cmp_log_handles_multi_byte_widths() {
	mut c := new_cmp_log()
	// width 2: a = 'MA', b = 'GA' in memory order
	data := [u8(2), 0x41, 0x4d, 0x41, 0x47]
	added := c.ingest(data)
	assert added == 2
	assert c.tokens[0] == [u8(0x41), 0x4d]
	assert c.tokens[1] == [u8(0x41), 0x47]
}

fn test_find_occurrences() {
	data := [u8(1), 2, 1, 2, 1]
	assert find_occurrences(data, [u8(1), 2], 10) == [0, 2]
	assert find_occurrences(data, [u8(1), 2], 1) == [0]
	assert find_occurrences(data, [u8(9)], 10).len == 0
}

fn test_splice_bytes() {
	data := [u8(1), 2, 3, 4]
	assert splice_bytes(data, 1, 2, [u8(9)]) == [u8(1), 9, 4]
	assert splice_bytes(data, 0, 0, [u8(9)]) == [u8(9), 1, 2, 3, 4]
	assert splice_bytes(data, 4, 0, [u8(9)]) == [u8(1), 2, 3, 4, 9]
}
