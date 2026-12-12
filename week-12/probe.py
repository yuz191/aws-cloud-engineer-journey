"""Hit the ALB a few times a second and log every failure with a timestamp.

Usage: python3 probe.py http://<alb-dns> <seconds> [log-file]
Used during the AZ drill to measure how long users actually saw errors.
"""
import signal
import sys
import time
import urllib.request

url = sys.argv[1].rstrip("/") + "/properties/R100234"
seconds = int(sys.argv[2])
out = open(sys.argv[3], "w") if len(sys.argv) > 3 else sys.stdout
start = time.time()
ok = failed = 0
first_fail = last_fail = None
stopped = False


def stop(*_):
    # The drill script kills the probe when it's done; still print the summary.
    global stopped
    stopped = True


signal.signal(signal.SIGTERM, stop)

while not stopped and time.time() - start < seconds:
    t = time.time()
    try:
        with urllib.request.urlopen(url, timeout=3) as r:
            r.read()
        ok += 1
    except Exception as e:
        failed += 1
        first_fail = first_fail or t
        last_fail = t
        print(f"{time.strftime('%H:%M:%S', time.localtime(t))} FAIL {e}", file=out, flush=True)
    time.sleep(max(0, 0.25 - (time.time() - t)))

print(f"requests={ok + failed} failed={failed}", file=out)
if first_fail:
    print(f"errors from {time.strftime('%H:%M:%S', time.localtime(first_fail))} "
          f"to {time.strftime('%H:%M:%S', time.localtime(last_fail))} "
          f"({last_fail - first_fail:.0f}s)", file=out)
out.flush()
