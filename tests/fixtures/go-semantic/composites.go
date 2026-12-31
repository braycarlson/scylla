package sample

import "net/url"

type labels map[string]int

type options struct {
	count int
}

type Set[T comparable] map[T]struct{}

func keyed(count int, key string) {
	const first = 0

	_ = map[string]int{key: count}
	_ = []int{first: count}
	_ = labels{key: count}
	_ = url.Values{key: nil}
	_ = url.URL{Host: key}
	_ = options{count: count}
	_ = []*options{{count: count}}
	_ = map[string][]int{key: {first: count}}
	_ = map[options]int{{count: count}: count}
	_ = Set[string]{key: {}}
	_ = struct{ count int }{count: count}
}

func shadowed(key string) {
	type labels struct {
		key string
	}

	_ = labels{key: key}
}

func local(key string) {
	type names map[string]bool

	_ = names{key: true}
}
