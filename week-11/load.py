"""Send many requests to PropertyLite so the Fargate task's CPU goes up.

Usage: python3 load.py http://<task-ip>:8080 [seconds] [threads]
"""
import sys
import threading
import time
import urllib.request

base = sys.argv[1].rstrip("/")
seconds = int(sys.argv[2]) if len(sys.argv) > 2 else 600
threads = int(sys.argv[3]) if len(sys.argv) > 3 else 64
paths = ["/properties", "/properties?city=Irvine", "/properties/R100234", "/health"]
stop_at = time.time() + seconds
ok = errors = 0
lock = threading.Lock()


def worker(n):
    global ok, errors
    i = n
    while time.time() < stop_at:
        try:
            with urllib.request.urlopen(base + paths[i % len(paths)], timeout=5) as r:
                r.read()
            with lock:
                ok += 1
        except Exception:
            with lock:
                errors += 1
        i += 1


for n in range(threads):
    threading.Thread(target=worker, args=(n,), daemon=True).start()

while time.time() < stop_at:
    time.sleep(30)
    print(f"{time.strftime('%H:%M:%S')}  ok={ok}  errors={errors}", flush=True)
