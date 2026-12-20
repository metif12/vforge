module vforge

// Schedule selects how energy is distributed across corpus entries.
pub enum Schedule {
	fast
	explore
	exploit
	rare
	coe
	lin
	quad
}

// parse_schedule maps a CLI name to a schedule.
pub fn parse_schedule(name string) ?Schedule {
	match name {
		'fast' {
			return Schedule.fast
		}
		'explore' {
			return Schedule.explore
		}
		'exploit' {
			return Schedule.exploit
		}
		'rare' {
			return Schedule.rare
		}
		'coe' {
			return Schedule.coe
		}
		'lin' {
			return Schedule.lin
		}
		'quad' {
			return Schedule.quad
		}
		else {}
	}
	return none
}

// energy scores an entry for the next mutation. Higher means more likely.
pub fn energy(sch Schedule, e QueueEntry, avg_ms f64) f64 {
	speed := if avg_ms > 0.0 {
		1.0 / (1.0 + avg_ms / 20.0)
	} else {
		1.0
	}
	rarity := 1.0 / (1.0 + f64(e.hits))
	depth := 1.0 + f64(e.depth) / 16.0
	mut score := match sch {
		.fast { 100.0 * speed }
		.explore { 100.0 * (1.0 + f64(e.edges) / 100.0) }
		.exploit { 100.0 * (1.0 + f64(e.edges) / 50.0) * speed }
		.rare { 800.0 * rarity }
		.coe { 100.0 * speed * depth }
		.lin { 100.0 * f64(e.depth + 1) }
		.quad { 100.0 * f64((e.depth + 1) * (e.depth + 1)) }
	}
	score *= depth
	score *= speed
	score *= e.boost
	if e.unstable {
		score *= 0.2
	}
	if score < 1.0 {
		score = 1.0
	}
	return score
}
