module vforge

import os

// coverage_target returns a copy of base with the coverage bridge environment.
pub fn coverage_target(base Target, map_path string, map_size int) Target {
	mut env := map[string]string{}
	for k, v in base.env {
		env[k] = v
	}
	env['VF_MAP_PATH'] = map_path
	env['VF_MAP_SIZE'] = map_size.str()
	return Target{
		cmd:        base.cmd
		args:       base.args
		timeout_ms: base.timeout_ms
		env:        env
	}
}

// minimize_crash shrinks data while preserving its crash signature.
pub fn minimize_crash(target Target, data []u8) ![]u8 {
	tmp := os.join_path(os.temp_dir(), 'vforge-tmin-${hash_bytes(data)}.input')
	defer {
		os.rm(tmp) or {}
	}
	orig := target.run(data, tmp)!
	expected := signature(orig)
	return minimize_input(data, fn [target, tmp, expected] (cand []u8) bool {
		res := target.run(cand, tmp) or { return false }
		return signature(res) == expected
	})
}

// cmin_corpus keeps the smallest subset of a corpus that covers the same
// edges, writing the chosen files to output_dir. It returns how many were kept.
pub fn cmin_corpus(target Target, corpus_dir string, output_dir string, map_size int) !int {
	if !os.exists(corpus_dir) {
		return error('corpus not found: ${corpus_dir}')
	}
	os.mkdir_all(output_dir)!
	tmp := os.join_path(os.temp_dir(), 'vforge-cmin.input')
	map_path := os.join_path(os.temp_dir(), 'vforge-cmin.map')
	defer {
		os.rm(tmp) or {}
		os.rm(map_path) or {}
	}
	ct := coverage_target(target, map_path, map_size)
	mut names := os.ls(corpus_dir)!
	names.sort()
	mut items := []CorpusItem{}
	mut files := []string{}
	for name in names {
		path := os.join_path(corpus_dir, name)
		if !os.is_file(path) {
			continue
		}
		data := os.read_bytes(path)!
		os.rm(map_path) or {}
		ct.run(data, tmp) or { continue }
		if !os.exists(map_path) {
			continue
		}
		map_data := os.read_bytes(map_path)!
		mut cov := new_coverage(map_size)
		cov.harvest(map_data)
		edges := cov.edge_indices()
		if edges.len == 0 {
			continue
		}
		items << CorpusItem{
			id:    items.len
			edges: edges
		}
		files << path
	}
	chosen := minimize_corpus(items)
	for id in chosen {
		name := os.file_name(files[id])
		content := os.read_bytes(files[id])!
		os.write_bytes(os.join_path(output_dir, name), content)!
	}
	return chosen.len
}
