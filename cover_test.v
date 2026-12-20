module vforge

fn test_harvest_detects_new_edges_once() {
	mut c := new_coverage(16)
	mut data := []u8{len: 16}
	data[3] = 1
	h1 := c.harvest(data)
	assert h1.new_edges == 1
	assert h1.edges == 1
	h2 := c.harvest(data)
	assert h2.new_edges == 0
	assert h2.edges == 1
}

fn test_harvest_counts_edges_not_bytes() {
	mut c := new_coverage(16)
	mut data := []u8{len: 16}
	data[1] = 1
	data[2] = 1
	h := c.harvest(data)
	assert h.edges == 2
	assert h.new_edges == 2
}

fn test_fingerprint_differs_by_edge() {
	mut a := new_coverage(16)
	mut b := new_coverage(16)
	mut da := []u8{len: 16}
	mut db := []u8{len: 16}
	da[1] = 1
	db[2] = 1
	assert a.harvest(da).fingerprint != b.harvest(db).fingerprint
}

fn test_queue_dedups_by_content() {
	mut q := Queue{}
	assert q.add([u8(1), 2, 3], 10, 1, 0, 0)
	assert !q.add([u8(1), 2, 3], 20, 2, 0, 0)
	assert q.add([u8(1), 2], 30, 1, 0, 0)
	assert q.len() == 2
}

fn test_queue_pick_returns_entry() {
	mut q := Queue{}
	q.add([u8(1)], 1, 1, 0, 0)
	q.add([u8(2)], 2, 1, 0, 0)
	mut rng := new_rng(5)
	e := q.pick(mut rng, Schedule.rare, 1.0)
	assert e.data.len == 1
}

fn test_parse_schedule() {
	s := parse_schedule('rare') or { panic('rare should parse') }
	assert s == Schedule.rare
	assert parse_schedule('nope') == none
}

fn test_energy_is_positive_for_every_schedule() {
	e := QueueEntry{
		edges: 10
		depth: 2
	}
	schedules := [Schedule.fast, Schedule.explore, Schedule.exploit, Schedule.rare, Schedule.coe,
		Schedule.lin, Schedule.quad]
	for sch in schedules {
		assert energy(sch, e, 2.0) > 0.0
	}
}
