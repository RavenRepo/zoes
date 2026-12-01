package sysstat

import (
	"os/user"
	"strconv"
	"sync"
)

var userNames sync.Map

// userName caches by uid: a process list repeats a handful of users, and a
// lookup without cgo re-reads /etc/passwd.
func userName(uid uint32) string {
	if n, ok := userNames.Load(uid); ok {
		return n.(string)
	}
	name := strconv.FormatUint(uint64(uid), 10)
	if u, err := user.LookupId(name); err == nil {
		name = u.Username
	}
	userNames.Store(uid, name)
	return name
}
