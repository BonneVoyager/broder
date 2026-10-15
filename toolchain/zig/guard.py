import ctypes, fcntl, os, signal, subprocess, sys, time
from pathlib import Path
lock_path = Path(__file__).resolve().parents[2] / ".build" / "zig-build.lock"
lock_path.parent.mkdir(parents=True, exist_ok=True)
lock = lock_path.open("w")
fcntl.flock(lock, fcntl.LOCK_EX)
limit_kib = 48 * 1024 * 1024
class Usage(ctypes.Structure):
    _fields_ = [('uuid',ctypes.c_ubyte*16)] + [(n,ctypes.c_uint64) for n in ('user','sys','idle','interrupt','pageins','wired','resident','footprint','start','exit')]
libproc = ctypes.CDLL('/usr/lib/libproc.dylib')
def footprint(pid, fallback):
    usage = Usage()
    if libproc.proc_pid_rusage(pid, 0, ctypes.byref(usage)) == 0:
        return max(usage.resident, usage.footprint) // 1024
    return fallback
started = time.monotonic()
p = subprocess.Popen(sys.argv[1:], start_new_session=True)
os.setpriority(os.PRIO_PROCESS, p.pid, 15)
peak = 0
reason = None
try:
    while p.poll() is None:
        rows = subprocess.check_output(['ps', '-Ao', 'pid=,pgid=,rss='], text=True)
        rss = sum(footprint(int(r.split()[0]),int(r.split()[2])) for r in rows.splitlines() if len(r.split()) == 3 and int(r.split()[1]) == p.pid)
        peak = max(peak, rss)
        pressure = subprocess.run(['sysctl', '-n', 'kern.memorystatus_vm_pressure_level'], text=True, capture_output=True).stdout.strip()
        if rss > limit_kib:
            reason = 'process group exceeded 48 GiB physical footprint'
        elif pressure and pressure != '1':
            reason = 'system memory pressure increased: ' + pressure
        if reason:
            os.killpg(p.pid, signal.SIGTERM)
            try: p.wait(timeout=2)
            except subprocess.TimeoutExpired: os.killpg(p.pid, signal.SIGKILL)
            break
        time.sleep(0.25)
finally:
    if p.poll() is None:
        os.killpg(p.pid, signal.SIGKILL)
    p.wait()
    print(f'GUARD: exit={p.returncode} peak memory={peak / 1024:.0f} MiB elapsed={time.monotonic()-started:.1f}s stop={reason}', flush=True)
sys.exit(124 if reason else p.returncode)
