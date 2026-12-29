#!/usr/bin/python3 -I
# The program in the shell's terminal for browser_keys.sh: it takes the terminal as it is (raw: no line editing, no
# signals from keys) and writes every byte the terminal sends it to the file named by argument 1, so the check sees
# exactly what each key gave the shell.
import os, sys, tty

out = os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
tty.setraw(0)
os.write(1, b"recording\r\n")
while True:
    data = os.read(0, 4096)
    if not data:
        break
    os.write(out, data)
