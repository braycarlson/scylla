package fixtures

unchecked :: proc(values: []int) -> int {
	total := 0

	#no_bounds_check {
		total += values[0]
	}

	#no_bounds_check {
		total += values[1]
	}

	return total
}
