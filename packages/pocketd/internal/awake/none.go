//go:build !darwin

package awake

// none holds nothing, for hosts with no sleep holder.
type none struct{}

func (none) Hold(string) error { return nil }
func (none) Release() error    { return nil }
