package reagence_lib

Noncanonical_Morgan_Table :: struct {
	// - Indexed by: Atom
	// - Is index into: numbering of source atoms
	from:         []int,
	// - Indexed by: Cycle
	// - Is index into: numbering of source atoms
	// - INVARIANT: sorted lexicographically // TODO should this only true for the canonical version?
	ring_closure: []struct {
		from: int,
		to:   int,
	},
	// - Indexed by: Atom
	element:      []Element,
	// - Indexed by: Atom
	hydrogens:    []int,
	total_charge: int,
}
