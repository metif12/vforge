module vforge

fn test_divergence_detects_crash_only_on_one_side() {
	main_res := ExecResult{
		code: 0xC0000005
	}
	ref_res := ExecResult{
		code: 0
	}
	assert is_divergence(main_res, ref_res)
	assert is_divergence(ref_res, main_res)
}

fn test_divergence_detects_different_exit_codes() {
	assert is_divergence(ExecResult{
		code: 1
	}, ExecResult{
		code: 2
	})
}

fn test_no_divergence_for_matching_runs() {
	assert !is_divergence(ExecResult{
		code: 0
	}, ExecResult{
		code: 0
	})
	assert !is_divergence(ExecResult{
		code: 1
	}, ExecResult{
		code: 1
	})
}

fn test_divergence_detects_timeout_against_clean_exit() {
	assert is_divergence(ExecResult{
		timed_out: true
	}, ExecResult{
		code: 0
	})
}
