"""limited.py — run one command with a time limit. Imported by doctor.py, magerun.sh and pending.sh."""
import os
import re
import signal
import subprocess

ANSI = re.compile(r'\x1b\[[0-9;?]*[A-Za-z]')


def clean(value, limit=200):
    """Text of another program or of a project file, on one line and without control characters."""
    text = ANSI.sub('', str(value))
    text = re.sub(r'[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2066-\u2069]+', ' ', text).strip()
    return text if len(text) <= limit else text[:limit] + '…'


def seconds(default=60):
    """The limit per command: M2_CHECK_TIMEOUT, when it is a whole number above 0."""
    raw = os.environ.get('M2_CHECK_TIMEOUT', '')
    return int(raw) if re.fullmatch(r'[1-9][0-9]{0,4}', raw) else default


def run(argv, limit, stdin='', env=None, cwd=None):
    """(exit code, stdout, stderr). The code is None after a timeout and 127 when it cannot start.

    No shell is involved. The process gets its own group, so that its children end with it.
    """
    try:
        process = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   env=env, cwd=cwd, start_new_session=True)
    except (OSError, ValueError) as error:
        return 127, '', str(error)
    try:
        out, err = process.communicate(stdin.encode(), timeout=limit)
        code = process.returncode
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except OSError:
            process.kill()
        process.communicate()
        return None, '', ''
    return code, out.decode(errors='replace'), err.decode(errors='replace')
