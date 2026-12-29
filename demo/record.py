#!/usr/bin/env python3
"""Record demo/argonaut.cast: Neovim with Argonaut editing demo/example.lua.

Runs Neovim in a pseudo-terminal, types into it and saves the output as an
asciicast v2 recording, which agg (https://github.com/asciinema/agg) renders
into the README's GIF:

    PYTHONPATH=/path/to/pyte python3 demo/record.py [output.cast]

pyte (a terminal emulator, pip install pyte) lets the script wait for text
to appear on screen instead of guessing timings, so the recording is the same
every time.

The demo: swap two arguments, wrap a long table with :ArgonautFit, move
between its arguments and delete one with text objects, unwrap it again now
that it fits, then toggle a call whose string contains a comma.
"""

import fcntl
import json
import os
import pty
import re
import select
import struct
import sys
import tempfile
import termios
import threading
import time

import pyte

# 80 columns render (agg, font size 16) about 790px wide, which fits GitHub's
# README column without scaling.
COLS, ROWS = 80, 15
DEMO = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(DEMO, 'argonaut.cast')


class Screen(pyte.Screen):
    """A pyte screen whose replies (cursor position, device attributes) reach
    the program, like a real terminal's."""

    reply = None

    def write_process_input(self, data):
        if self.reply:
            self.reply(data)


# Neovim asks for the background color at startup (OSC 11, ended by BEL or ST)
# and warns if the terminal does not answer; answer dark, as most themes are.
BACKGROUND = re.compile(rb'\x1b\]11;\?(\x07|\x1b\\)')
# pyte prints DCS strings (Neovim's XTGETTCAP queries) that terminals hide.
DCS = re.compile(rb'\x1bP[^\x1b]*\x1b\\')


class Recorder:
    def __init__(self):
        self.screen = Screen(COLS, ROWS)
        self.screen.reply = lambda data: os.write(self.fd, data.encode())
        self.stream = pyte.ByteStream(self.screen)
        self.events, self.lock = [], threading.Lock()
        self.start = None
        self.stopped = False

    def spawn(self, argv, env):
        pid, fd = pty.fork()
        if pid == 0:
            os.chdir(DEMO)
            os.execvpe(argv[0], argv, env)
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack('HHHH', ROWS, COLS, 0, 0))
        self.pid, self.fd = pid, fd
        self.start = time.monotonic()
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        while True:
            try:
                ready, _, _ = select.select([self.fd], [], [], 0.1)
                if not ready:
                    continue
                data = os.read(self.fd, 65536)
            except OSError:
                return
            if not data:
                return
            for m in BACKGROUND.finditer(data):
                os.write(self.fd, b'\x1b]11;rgb:1e1e/1e1e/2e2e' + m.group(1))
            with self.lock:
                if not self.stopped:
                    self.events.append((time.monotonic() - self.start, data))
                self.stream.feed(DCS.sub(b'', data))

    def text(self):
        with self.lock:
            return '\n'.join(self.screen.display)

    def wait(self, needle, timeout=15):
        deadline = time.monotonic() + timeout
        while needle not in self.text():
            if time.monotonic() > deadline:
                sys.exit(f'timed out waiting for {needle!r}:\n{self.text()}')
            time.sleep(0.05)

    def wait_gone(self, needle, timeout=15):
        deadline = time.monotonic() + timeout
        while needle in self.text():
            if time.monotonic() > deadline:
                sys.exit(f'timed out waiting for {needle!r} to go:\n{self.text()}')
            time.sleep(0.05)

    def keys(self, data, pause=0.0):
        os.write(self.fd, data.encode())
        time.sleep(pause)

    def type(self, text, each=0.045):
        for ch in text:
            self.keys(ch, each)

    def command(self, text, pause=1.6):
        """Type an Ex command so it shows in the command line, then run it."""
        self.keys(':', 0.25)
        self.type(text)
        time.sleep(0.5)
        self.keys('\r', pause)

    def normal(self, keys, each=0.4, pause=1.0):
        """Type Normal mode keys slowly enough for 'showcmd' to show them."""
        self.keys('\x0c', 0.3)  # <C-L> clears the last command from the command line.
        for ch in keys:
            self.keys(ch, each)
        time.sleep(pause)

    def snapshot(self, name):
        with open(os.path.join(tempfile.gettempdir(), f'argonaut-demo-{name}.txt'), 'w') as f:
            f.write(self.text() + '\n')

    def save(self, path):
        with self.lock:
            self.stopped = True
            events = list(self.events)
        header = {
            'version': 2,
            'width': COLS,
            'height': ROWS,
            'timestamp': int(time.time()),
            'idle_time_limit': 2,
            'env': {'TERM': 'xterm-256color', 'SHELL': '/bin/sh'},
            'title': 'argonaut.nvim',
        }
        with open(path, 'w') as f:
            f.write(json.dumps(header) + '\n')
            for t, data in events:
                text = data.decode('utf-8', 'replace')
                f.write(json.dumps([round(t, 4), 'o', text]) + '\n')


def main():
    tmp = tempfile.mkdtemp(prefix='argonaut-demo-')
    env = dict(
        os.environ,
        TERM='xterm-256color',
        COLORTERM='truecolor',
        XDG_CONFIG_HOME=os.path.join(tmp, 'config'),
        XDG_DATA_HOME=os.path.join(tmp, 'data'),
        XDG_STATE_HOME=os.path.join(tmp, 'state'),
        XDG_CACHE_HOME=os.path.join(tmp, 'cache'),
    )
    # A runtime from another Neovim (e.g. inherited from a parent nvim) breaks
    # startup; let the binary find its own.
    env.pop('VIMRUNTIME', None)
    nvim = os.environ.get('NVIM_BIN', 'nvim')
    r = Recorder()
    r.spawn([nvim, '-u', os.path.join(DEMO, 'init.lua'), '-i', 'NONE', '-n', 'example.lua'], env)

    r.wait("greet('Hello'")
    time.sleep(1.2)

    # 1. Swap the arguments of a call into the right order.
    r.keys('5G', 0.3)
    r.keys('f\'', 0.6)
    r.command('ArgonautSwap next')
    r.wait("greet('world', 'Hello', '!')")
    r.snapshot('1-swap')

    # 2. The table is too long for one line: :ArgonautFit wraps it.
    r.keys('7G', 0.3)
    r.keys('fw', 0.6)
    r.command('ArgonautFit')
    r.wait("    border = 'rounded'")
    r.snapshot('2-wrap')

    # 3. Move to the title with ]a and delete it with daa.
    r.normal(']a]a', pause=0.6)
    r.normal('daa', pause=1.2)
    r.wait_gone('wrangler')
    r.snapshot('3-delete')

    # 4. Now it fits: :ArgonautFit unwraps it.
    r.command('ArgonautFit')
    r.wait("{ width = 80, height = 24, border = 'rounded' }")
    r.snapshot('4-unwrap')

    # 5. Toggle the innermost range; the comma in the string is not split.
    r.keys('2G', 0.3)
    r.keys('fg', 0.6)
    r.command('ArgonautToggle', pause=2.5)
    r.wait("        '%s, %s%s',")
    r.snapshot('5-toggle')

    r.save(OUT)
    r.keys('\x1b:qa!\r')
    try:
        os.waitpid(r.pid, 0)
    except ChildProcessError:
        pass
    output = b''.join(data for _, data in r.events).decode('utf-8', 'replace')
    problem = re.search(r'argonaut:|\bE\d{2,4}:|stack traceback|Press ENTER', output)
    if problem:
        os.remove(OUT)
        sys.exit(f'Neovim showed {problem.group(0)!r}; recording discarded')
    print(f'wrote {OUT} ({r.events[-1][0]:.1f}s)')


if __name__ == '__main__':
    main()
