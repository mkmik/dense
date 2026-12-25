import fcntl, os, pty, socket, struct, subprocess, sys, termios, threading, time
D = os.environ["D"]; ok = True
def frame(t, p=b""): return struct.pack("<IB", 1 + len(p), t) + p
def drain(fd):
    def f():
        try:
            while os.read(fd, 65536): pass
        except OSError: pass
    threading.Thread(target=f, daemon=True).start()
def shown(spec):
    subprocess.run([f"{D}/den-new", "send", "-f", spec, "stty size > " + spec + ".size"], check=True); time.sleep(1)
    return open(spec + ".size").read().strip()
for kind in ("new", "old"):
    for way in ("local", "ssh"):
        name = f"{kind}-{way}"; spec = f"{D}/{name}.yaml"
        open(spec, "w").write(f'apiVersion: den.mkm.pub/v1alpha1\nkind: Den\nmetadata: {{"name": "{name}"}}\nspec: {{"command": ["/bin/bash", "--norc"], "size": {{"cols": 120, "rows": 40}}}}\n')
        subprocess.run([f"{D}/den-{kind}", "apply", "-f", spec], check=True); time.sleep(1)
        sock = subprocess.run(f"{D}/den-new get -f {spec} -o json", shell=True, capture_output=True, text=True).stdout
        import json; sock = json.loads(sock)["status"]["socket"]
        cmd = [f"{D}/den-new", "attach", "-f", spec]
        if way == "ssh": cmd = ["ssh", "-tt", "-F", f"{D}/ssh_config", "me", " ".join(cmd)]
        m, s = pty.openpty(); fcntl.ioctl(s, termios.TIOCSWINSZ, struct.pack("HHHH", 45, 160, 1280, 720)); tty = os.ttyname(s)
        subprocess.Popen(cmd, stdin=s, stdout=s, stderr=s, start_new_session=True, preexec_fn=lambda: fcntl.ioctl(0, termios.TIOCSCTTY, 0)); drain(m); time.sleep(5)
        a = shown(spec)
        phone = socket.socket(socket.AF_UNIX); phone.connect(sock); phone.sendall(frame(1, struct.pack("<HHB", 39, 33, 1))); drain(phone.fileno()); time.sleep(1)
        b = shown(spec); time.sleep(3); b2 = shown(spec)
        subprocess.run([f"{D}/nudge", tty], check=True); time.sleep(1.5); c = shown(spec)
        subprocess.run([f"{D}/nudge", tty], check=True); time.sleep(1); d = shown(spec)
        phone.sendall(frame(4, b" ")); time.sleep(1); e = shown(spec)
        good = [a, b, b2, c, d, e] == ["45 160", "33 39", "33 39", "45 160", "45 160", "33 39"]; ok &= good
        print("NUDGE", name, "attached:", a, "| phone:", b, "| left alone:", b2, "| mouse:", c, "| mouse again:", d, "| phone types:", e, "|", "OK" if good else "WRONG", flush=True)
sys.exit(0 if ok else 1)
