//go:build darwin

package sysstat

/*
#cgo LDFLAGS: -framework IOKit -framework CoreFoundation
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <sys/types.h>
#include <sys/sysctl.h>
#include <sys/socket.h>
#include <net/if.h>
#include <net/route.h>
#include <net/if_mib.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <libproc.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/storage/IOBlockStorageDriver.h>
#include <CoreFoundation/CoreFoundation.h>

static mach_port_t host(void) {
	static mach_port_t h;
	if (!h) h = mach_host_self();
	return h;
}

static int cpu_ticks(uint64_t *busy, uint64_t *total) {
	host_cpu_load_info_data_t l;
	mach_msg_type_number_t n = HOST_CPU_LOAD_INFO_COUNT;
	if (host_statistics(host(), HOST_CPU_LOAD_INFO, (host_info_t)&l, &n) != KERN_SUCCESS) return -1;
	*busy = (uint64_t)l.cpu_ticks[CPU_STATE_USER] + l.cpu_ticks[CPU_STATE_SYSTEM] + l.cpu_ticks[CPU_STATE_NICE];
	*total = *busy + l.cpu_ticks[CPU_STATE_IDLE];
	return 0;
}

typedef struct { uint64_t app, wired, compressed, cached; } memparts;

static int mem_parts(memparts *m) {
	vm_statistics64_data_t v;
	mach_msg_type_number_t n = HOST_VM_INFO64_COUNT;
	vm_size_t page;
	if (host_page_size(host(), &page) != KERN_SUCCESS) return -1;
	if (host_statistics64(host(), HOST_VM_INFO64, (host_info64_t)&v, &n) != KERN_SUCCESS) return -1;
	uint64_t internal = v.internal_page_count, purgeable = v.purgeable_count;
	m->app = (internal > purgeable ? internal - purgeable : 0) * page;
	m->wired = (uint64_t)v.wire_count * page;
	m->compressed = (uint64_t)v.compressor_page_count * page;
	m->cached = ((uint64_t)v.external_page_count + purgeable) * page;
	return 0;
}

static int disk_bytes(uint64_t *rd, uint64_t *wr) {
	io_iterator_t it;
	if (IOServiceGetMatchingServices(0, IOServiceMatching("IOBlockStorageDriver"), &it) != KERN_SUCCESS) return -1;
	io_registry_entry_t e;
	while ((e = IOIteratorNext(it))) {
		CFDictionaryRef s = IORegistryEntryCreateCFProperty(e, CFSTR(kIOBlockStorageDriverStatisticsKey), kCFAllocatorDefault, 0);
		if (s) {
			int64_t v;
			CFNumberRef n = CFDictionaryGetValue(s, CFSTR(kIOBlockStorageDriverStatisticsBytesReadKey));
			if (n && CFNumberGetValue(n, kCFNumberSInt64Type, &v)) *rd += v;
			n = CFDictionaryGetValue(s, CFSTR(kIOBlockStorageDriverStatisticsBytesWrittenKey));
			if (n && CFNumberGetValue(n, kCFNumberSInt64Type, &v)) *wr += v;
			CFRelease(s);
		}
		IOObjectRelease(e);
	}
	IOObjectRelease(it);
	return 0;
}

typedef struct { char name[IFNAMSIZ]; uint64_t rx, tx; } nic;

// nics lists the interfaces that are not loopback. NET_RT_IFLIST2 names them
// but its byte counters wrap at 4 GB, so each one's are read from the ifmib.
static int nics(nic *out, int cap) {
	int mib[6] = {CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0};
	size_t len = 0;
	if (sysctl(mib, 6, NULL, &len, NULL, 0) < 0) return -1;
	len += len / 8;
	char *buf = malloc(len);
	if (!buf) return -1;
	if (sysctl(mib, 6, buf, &len, NULL, 0) < 0) { free(buf); return -1; }
	int n = 0;
	for (char *p = buf; p < buf + len && n < cap; ) {
		struct if_msghdr *ifm = (struct if_msghdr *)p;
		if (ifm->ifm_msglen == 0) break;
		if (ifm->ifm_type == RTM_IFINFO2) {
			struct if_msghdr2 *i2 = (struct if_msghdr2 *)ifm;
			if (!(i2->ifm_flags & IFF_LOOPBACK) && if_indextoname(i2->ifm_index, out[n].name)) {
				out[n].rx = i2->ifm_data.ifi_ibytes;
				out[n].tx = i2->ifm_data.ifi_obytes;
				int m[6] = {CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, i2->ifm_index, IFDATA_GENERAL};
				struct ifmibdata d;
				size_t dl = sizeof d;
				if (sysctl(m, 6, &d, &dl, NULL, 0) == 0) {
					out[n].rx = d.ifmd_data.ifi_ibytes;
					out[n].tx = d.ifmd_data.ifi_obytes;
				}
				n++;
			}
		}
		p += ifm->ifm_msglen;
	}
	free(buf);
	return n;
}

typedef struct {
	int ppid;
	uint32_t uid;
	uint64_t cpu_ms, rss, start_ms;
	char name[64];
} pinfo;

// pid_info is -1 for a process that is gone or whose BSD info is private to
// its owner (root's, mostly) and -2 for one whose task info (CPU time, memory)
// is; the rest of o is set then.
static int pid_info(int pid, pinfo *o) {
	struct proc_bsdinfo bi;
	struct proc_taskinfo ti;
	static mach_timebase_info_data_t tb;
	if (!tb.denom) mach_timebase_info(&tb);
	if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bi, sizeof bi) != sizeof bi) return -1;
	o->ppid = bi.pbi_ppid;
	o->uid = bi.pbi_uid;
	o->start_ms = bi.pbi_start_tvsec * 1000 + bi.pbi_start_tvusec / 1000;
	strlcpy(o->name, bi.pbi_name[0] ? bi.pbi_name : bi.pbi_comm, sizeof o->name);
	o->cpu_ms = 0;
	o->rss = 0;
	if (proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &ti, sizeof ti) != sizeof ti) return -2;
	o->cpu_ms = (ti.pti_total_user + ti.pti_total_system) * tb.numer / tb.denom / 1000000;
	o->rss = ti.pti_resident_size;
	return 0;
}
*/
import "C"

import (
	"encoding/binary"
	"errors"
	"runtime"
	"strings"
	"time"
	"unsafe"

	"golang.org/x/sys/unix"

	"pocketd/internal/proc"
)

// Read reports this machine. A process that exits mid-read is left out.
func Read(procs bool) (Stats, error) {
	st := Stats{T: time.Now().UnixMilli(), Cores: runtime.NumCPU()}

	var busy, total C.uint64_t
	if C.cpu_ticks(&busy, &total) != 0 {
		return st, errors.New("host_statistics: cpu load")
	}
	st.CPU = CPU{Busy: uint64(busy), Total: uint64(total)}
	var la [3]C.double
	C.getloadavg(&la[0], 3)
	st.Load = [3]float64{float64(la[0]), float64(la[1]), float64(la[2])}
	if tv, err := unix.SysctlTimeval("kern.boottime"); err == nil {
		st.Boot = int64(tv.Sec)
	}

	var err error
	if st.Mem, err = readMem(); err != nil {
		return st, err
	}
	st.Disk = readDisk()
	st.Net = readNet()

	st.Machine, _ = unix.Sysctl("machdep.cpu.brand_string")
	if v, err := unix.Sysctl("kern.osproductversion"); err == nil {
		st.System = "macOS " + v
	} else {
		st.System = "macOS"
	}

	if procs {
		st.Procs = readProcs()
	}
	return st, nil
}

func readMem() (Mem, error) {
	var p C.memparts
	if C.mem_parts(&p) != 0 {
		return Mem{}, errors.New("host_statistics64: vm info")
	}
	m := Mem{Parts: []Part{
		{Name: "App", Bytes: uint64(p.app)},
		{Name: "Wired", Bytes: uint64(p.wired)},
		{Name: "Compressed", Bytes: uint64(p.compressed)},
		{Name: "Cached", Bytes: uint64(p.cached), Cache: true},
	}}
	var err error
	if m.Total, err = unix.SysctlUint64("hw.memsize"); err != nil {
		return Mem{}, err
	}
	// struct xsw_usage: total, avail and used as uint64.
	if b, err := unix.SysctlRaw("vm.swapusage"); err == nil && len(b) >= 24 {
		m.SwapTotal = binary.NativeEndian.Uint64(b[0:])
		m.SwapUsed = binary.NativeEndian.Uint64(b[16:])
	}
	if lvl, err := unix.SysctlUint32("kern.memorystatus_vm_pressure_level"); err == nil {
		m.Pressure = pressureName(lvl)
	}
	return m, nil
}

func pressureName(level uint32) string {
	switch level {
	case 1:
		return "normal"
	case 2:
		return "elevated"
	case 4:
		return "high"
	}
	return ""
}

func readDisk() Disk {
	var rd, wr C.uint64_t
	C.disk_bytes(&rd, &wr)
	return Disk{Read: uint64(rd), Written: uint64(wr), Volumes: readVolumes()}
}

var macFS = map[string]bool{"apfs": true, "hfs": true, "msdos": true, "exfat": true, "ntfs": true, "ufs": true}

// readVolumes reports "/" and any other local volume. APFS volumes of one
// container share its space, so statfs on "/" already gives the container's
// used and total, and the /System/Volumes/* mounts (Data, Preboot, VM) would
// only repeat it. A read-only mount other than the sealed "/" is a mounted
// disk image, not storage the user fills.
func readVolumes() []Volume {
	n, err := unix.Getfsstat(nil, unix.MNT_NOWAIT)
	if err != nil || n <= 0 {
		return []Volume{}
	}
	fs := make([]unix.Statfs_t, n)
	if n, err = unix.Getfsstat(fs, unix.MNT_NOWAIT); err != nil {
		return []Volume{}
	}
	out := []Volume{}
	for _, f := range fs[:n] {
		point := unix.ByteSliceToString(f.Mntonname[:])
		if f.Flags&unix.MNT_LOCAL == 0 || f.Flags&unix.MNT_DONTBROWSE != 0 || strings.HasPrefix(point, "/System/Volumes/") ||
			!macFS[unix.ByteSliceToString(f.Fstypename[:])] || f.Blocks == 0 || f.Flags&unix.MNT_RDONLY != 0 && point != "/" {
			continue
		}
		bs := uint64(f.Bsize)
		out = append(out, Volume{Name: volumeName(point), Mount: point, Used: (f.Blocks - f.Bfree) * bs, Total: f.Blocks * bs})
	}
	return out
}

// virtualIface is an interface that carries traffic another one already
// counted (a VPN, a bridge) or none a user means (AirDrop's awdl).
func virtualIface(name string) bool {
	for _, p := range []string{"utun", "tailscale", "bridge", "awdl", "llw", "anpi", "gif", "stf", "ap"} {
		if strings.HasPrefix(name, p) {
			return true
		}
	}
	return false
}

func readNet() Net {
	var nics [64]C.nic
	n := int(C.nics(&nics[0], C.int(len(nics))))
	var out Net
	for i := range max(n, 0) {
		name := C.GoString(&nics[i].name[0])
		rx, tx := uint64(nics[i].rx), uint64(nics[i].tx)
		if virtualIface(name) || out.Iface != "" && rx+tx <= out.Rx+out.Tx {
			continue
		}
		out = Net{Iface: name, Rx: rx, Tx: tx}
	}
	return out
}

func readProcs() []Proc {
	n := int(C.proc_listallpids(nil, 0))
	if n <= 0 {
		return nil
	}
	pids := make([]C.int, n+n/8+16)
	n = int(C.proc_listallpids(unsafe.Pointer(&pids[0]), C.int(len(pids)*int(unsafe.Sizeof(pids[0])))))
	var out []Proc
	for _, pid := range pids[:max(n, 0)] {
		var pi C.pinfo
		if pid == 0 {
			continue
		}
		var p Proc
		if rc := C.pid_info(pid, &pi); rc == -1 {
			var ok bool
			if p, ok = restrictedProc(int(pid)); !ok {
				continue
			}
		} else {
			p = Proc{
				Pid: int(pid), Ppid: int(pi.ppid), User: userName(uint32(pi.uid)), Name: C.GoString(&pi.name[0]),
				CPUMs: uint64(pi.cpu_ms), RSS: uint64(pi.rss), Start: int64(pi.start_ms), Restricted: rc != 0,
			}
		}
		p.Cmd = p.Name
		if pr, err := proc.Read(int(pid)); err == nil && len(pr.Argv) > 0 {
			p.Cmd = capCmd(strings.Join(pr.Argv, " "))
		}
		out = append(out, p)
	}
	return out
}

// restrictedProc describes a process from kern.proc.pid, which anyone may
// read, when libproc refuses. It is false for one that is gone.
func restrictedProc(pid int) (Proc, bool) {
	kp, err := unix.SysctlKinfoProc("kern.proc.pid", pid)
	if err != nil || int(kp.Proc.P_pid) != pid {
		return Proc{}, false
	}
	return Proc{
		Pid: pid, Ppid: int(kp.Eproc.Ppid), User: userName(kp.Eproc.Ucred.Uid), Name: unix.ByteSliceToString(kp.Proc.P_comm[:]),
		Start: kp.Proc.P_starttime.Sec*1000 + int64(kp.Proc.P_starttime.Usec)/1000, Restricted: true,
	}, true
}
