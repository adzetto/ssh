import os
import sys
import time
import ctypes
import subprocess
from ctypes import wintypes

folder = os.path.abspath(sys.argv[1])
workers = int(sys.argv[2]) if len(sys.argv) > 2 else 1
threads = int(sys.argv[3]) if len(sys.argv) > 3 else 0
script = sys.argv[4] if len(sys.argv) > 4 else "2_flagellum_driver.py"
if threads <= 0:
    threads = max(1, (os.cpu_count() or 2) // workers)


class PowerThrottling(ctypes.Structure):
    _fields_ = [("Version", wintypes.ULONG), ("ControlMask", wintypes.ULONG), ("StateMask", wintypes.ULONG)]


kernel32 = ctypes.windll.kernel32
kernel32.GetCurrentProcess.restype = wintypes.HANDLE
kernel32.SetProcessInformation.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]


def no_throttling(handle):
    state = PowerThrottling(1, 0x1 | 0x4, 0)
    return kernel32.SetProcessInformation(wintypes.HANDLE(handle), 4, ctypes.byref(state), ctypes.sizeof(state))


no_throttling(kernel32.GetCurrentProcess())

env = os.environ.copy()
for key in ("NUMBA_NUM_THREADS", "OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS"):
    env[key] = str(threads)
env["PYTHONUNBUFFERED"] = "1"

logs = os.path.join(folder, "kosu_logs")
os.makedirs(logs, exist_ok=True)
driver = os.path.join(folder, script)
flags = subprocess.CREATE_NEW_PROCESS_GROUP | subprocess.CREATE_NO_WINDOW

with open(os.path.join(logs, "baslatici.log"), "a") as out:
    out.write(f"{time.ctime()}  {workers} isci, isci basi {threads} thread, {folder}\n")
    for k in range(workers):
        log = open(os.path.join(logs, f"worker{k + 1}.log"), "a")
        proc = subprocess.Popen([sys.executable, "-u", driver], cwd=folder, stdout=log, stderr=subprocess.STDOUT, env=env, creationflags=flags)
        ok = no_throttling(int(proc._handle))
        out.write(f"  isci {k + 1}: pid {proc.pid}, yavaslatma kapali: {bool(ok)}\n")
        out.flush()
        if k < workers - 1:
            time.sleep(30)
