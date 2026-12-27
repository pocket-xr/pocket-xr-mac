import os, signal, socket, struct, subprocess, sys, time

s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0))
s.settimeout(8)
p = subprocess.Popen([sys.argv[1], "--port", str(s.getsockname()[1])], stdout=subprocess.PIPE, text=True,
                     env=dict(os.environ, FAKE_ABSENT="1"))
got = []
try:
    while len(got) < 400:
        d = s.recv(256)
        assert len(d) == 48, len(d)
        got.append((time.monotonic(),) + struct.unpack("<6d", d))
finally:
    p.send_signal(signal.SIGTERM)
    out = p.communicate(timeout=5)[0]
span = got[-1][0] - got[0][0]
assert p.returncode == 0 and out.rstrip().endswith("stopped"), out
assert "not ready" in out and "tracking steady" in out, out
for g in got:
    assert all(abs(a - b) < 1e-3 for a, b in zip(g[1:4], (1.0, -0.1, 0.2))), g
    assert abs(g[5] - 10) < 1e-2 and abs(g[6] - 5) < 1e-2, g
assert got[0][4] >= 9.9, "a pose went out before the tracking was steady: %r" % (got[0],)
turn = (got[-1][4] - got[0][4]) / span
assert abs(turn - 20) < 1, turn
assert 150 < len(got) / span < 260, len(got) / span
print("bridge: passed, %.0f poses a second, turning %.1f degrees a second" % (len(got) / span, turn))
