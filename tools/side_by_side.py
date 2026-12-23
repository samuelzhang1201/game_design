"""Run commands side by side and fail if any of them fails.

    printf '%s\n' 'python3 a.py' 'python3 b.py' | python3 tools/side_by_side.py

One shell command a line; empty lines and lines that begin with # are left out. Each command's
output is printed whole when it ends, with its seconds, and the failed ones are named again at the
end. As many run at once as --jobs says (default: four times the processors, for commands that
mostly wait on git and child processes).
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
import subprocess
import sys
import time


def run(command):
    start = time.monotonic()
    done = subprocess.run(command, shell=True, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT)
    return done.returncode, done.stdout.decode(errors='replace'), time.monotonic() - start


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--jobs', type=int, default=4 * (os.cpu_count() or 1))
    jobs = parser.parse_args().jobs
    commands = [line.strip() for line in sys.stdin if line.strip() and not line.strip().startswith('#')]
    if not commands:
        print('side_by_side: no command given', file=sys.stderr)
        return 2
    failed = []
    with ThreadPoolExecutor(max(jobs, 1)) as pool:
        running = {pool.submit(run, command): command for command in commands}
        for future in as_completed(running):
            code, output, seconds = future.result()
            print(f'== {running[future]} ({seconds:.1f} s, exit {code})\n{output.rstrip()}', flush=True)
            if code != 0:
                failed.append(running[future])
    for command in failed:
        print(f'FAILED: {command}')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
