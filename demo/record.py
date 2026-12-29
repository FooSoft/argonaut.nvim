#!/usr/bin/env python3
"""Record demo/argonaut.cast: Neovim with Argonaut editing demo/example.lua.

Runs Neovim in a pseudo-terminal, types into it and saves the output as an
asciicast v2 recording, which agg (https://github.com/asciinema/agg) renders
into the README's GIF:

    PYTHONPATH=/path/to/pyte python3 demo/record.py [output.cast]

pyte (a terminal emulator, pip install pyte) lets the script wait for text
to appear on screen instead of guessing timings, so the recording is the same
every time.

The demo: wrap a long call and the table nested in it with :ArgonautToggle,
then toggle the table back; wrap a long table with :ArgonautFit, delete two
of its arguments with a counted text object and unwrap it again now that it
fits; finally reorder parameters and arguments with :ArgonautSwap, including
an argument that is itself a call.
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
COLS, ROWS = 80, 20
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

    def type(self, text, each=0.035):
        for ch in text:
            self.keys(ch, each)

    def command(self, text, pause=1.1):
        """Type an Ex command so it shows in the command line, then run it."""
        self.keys(':', 0.2)
        self.type(text)
        time.sleep(0.35)
        self.keys('\r', pause)

    def normal(self, keys, each=0.3, pause=0.8):
        """Type Normal mode keys slowly enough for 'showcmd' to show them."""
        self.keys('\x0c', 0.2)  # <C-L> clears the last command from the command line.
        for ch in keys:
            self.keys(ch, each)
        time.sleep(pause)

    def snapshot(self, name):
        with open(os.path.join(tempfile.gettempdir(), f'argonaut-demo-{name}.txt'), 'w') as f:
            with self.lock:
                cursor = self.screen.cursor
                f.write(f'cursor at row {cursor.y + 1}, column {cursor.x + 1}\n')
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

    r.wait('local win')
    time.sleep(1.2)

    # 1. Toggle wraps the innermost range at the cursor: first a call, then the
    # table nested in it. Toggling again unwraps the table.
    r.keys('3G^', 0.25)
    r.keys('fb', 0.4)
    r.command('ArgonautToggle')
    r.wait('    buf,')
    r.snapshot('1-wrap-call')
    r.keys('6G^', 0.25)
    r.keys('f{w', 0.4)
    r.command('ArgonautToggle')
    r.wait('      title = title,')
    r.snapshot('2-wrap-table')
    r.command('ArgonautToggle', pause=1.3)
    r.wait_gone('      title = title,')
    r.snapshot('3-unwrap-table')

    # 2. The window config is too long for one line: :ArgonautFit wraps it.
    # ]a moves between arguments and d2aa deletes two, after which the table
    # fits and :ArgonautFit unwraps it.
    r.keys('2G^', 0.25)
    r.keys('fw', 0.4)
    r.command('ArgonautFit')
    r.wait('    noautocmd = true,')
    r.snapshot('4-fit-wrap')
    r.normal(']a]a', pause=0.4)
    r.normal('d2aa', pause=1.1)
    r.wait_gone('noautocmd')
    r.snapshot('5-delete')
    r.command('ArgonautFit')
    r.wait("local cfg = { width = 50, height = 9, relative = 'win', row = 1, col = 2 }")
    r.snapshot('6-fit-unwrap')

    # 3. Swap the parameters, then the arguments at the call site, one of
    # which is a call with its own commas.
    r.keys('1G^', 0.25)
    r.keys('f(l', 0.4)
    r.command('ArgonautSwap next')
    r.wait('open(buf, title)')
    r.snapshot('7-swap-params')
    r.keys('G^', 0.25)
    r.keys("f'", 0.4)
    r.command('ArgonautSwap next', pause=0.8)
    r.wait("open(vim.api.nvim_create_buf(false, true), 'Argonaut')")
    r.snapshot('8-swap-args')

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
