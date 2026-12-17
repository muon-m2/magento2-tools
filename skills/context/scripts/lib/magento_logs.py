"""magento_logs.py — reads Magento log entries and report files, and makes their text safe to print.

Used by debug (errors.sh, log-triage.sh) and feature (smoke-tail-since.sh). Standard library only.
Start it as `python3 -I -B`.

Log text is customer data. Only the result of normalise() may be printed: values are replaced by
placeholders, and data dumps are cut off. The same text is the key under which equal messages are counted.
A value in plain words, such as a person's name in the middle of a sentence, cannot be recognised.
"""
import functools
import gzip
import io
import ipaddress
import json
import os
import re
import stat
import unicodedata
from datetime import datetime, timezone

LEVEL_RANK = {
    'DEBUG': 1, 'INFO': 2, 'NOTICE': 3, 'WARNING': 4,
    'ERROR': 5, 'CRITICAL': 6, 'ALERT': 7, 'EMERGENCY': 8,
}

# Magento's default Monolog line: "[ts] channel.LEVEL: message context extra".
HEADER_RE = re.compile(
    r'^\[(?P<ts>[^\]]+)\]\s+(?P<channel>[\w.\-]+)\.(?P<level>%s):\s?(?P<msg>.*)$'
    % '|'.join(LEVEL_RANK)
)
# What PHP itself writes when error_log points into var/log.
PHP_RE = re.compile(r'^\[(?P<ts>[^\]]+)\]\s+(?P<msg>PHP (?P<kind>[A-Z][a-z]+(?: [a-z]+){0,2}):\s.*)$')
LOG_NAME_RE = re.compile(r'\.log(?:[.-][\w.-]*)?$')
PACKED_RE = re.compile(r'\.(?:bz2|xz|zst|zip|lz4)$')

MAX_LINE = 64 * 1024       # of one line, the rest is skipped
MAX_ENTRY = 32 * 1024      # of the text kept for one entry
MAX_MESSAGE = 4000         # of the text that normalise() looks at
MAX_REPORT = 256 * 1024


def parse_ts(text):
    """Aware datetime, or None. Magento's logger writes UTC, so no timezone means UTC."""
    text = text.strip()
    try:
        ts = datetime.fromisoformat(text.replace('Z', '+00:00'))
        return ts if ts.tzinfo else ts.replace(tzinfo=timezone.utc)
    except ValueError:
        pass
    for fmt, size in (('%Y-%m-%d %H:%M:%S', 19), ('%Y-%m-%dT%H:%M:%S', 19), ('%d-%b-%Y %H:%M:%S', 20)):
        try:
            return datetime.strptime(text[:size], fmt).replace(tzinfo=timezone.utc)
        except ValueError:
            continue
    return None


# --- reading -----------------------------------------------------------------------------------------

class Unreadable(Exception):
    """The file cannot be used. The message says why."""


def open_regular(path):
    """(binary file, stat). Never blocks on a pipe."""
    try:
        fd = os.open(path, os.O_RDONLY | getattr(os, 'O_NONBLOCK', 0))
    except OSError as exc:
        raise Unreadable(exc.strerror or 'cannot open')
    fh = os.fdopen(fd, 'rb')
    st = os.fstat(fh.fileno())
    if not stat.S_ISREG(st.st_mode):
        fh.close()
        raise Unreadable('not a regular file')
    return fh, st


class Entry:
    """One log entry: its header and the lines below it. level is None for a line without a header."""
    __slots__ = ('ts', 'level', 'msg', 'text', 'size')

    def __init__(self, ts, level, msg):
        self.ts, self.level, self.msg = ts, level, msg
        self.text, self.size = [msg], len(msg)

    def add(self, line):
        if self.size < MAX_ENTRY:
            self.text.append(line)
            self.size += len(line)

    def body(self):
        return '\n'.join(self.text)[:MAX_ENTRY]


class LogFile:
    """Entries of one log file, read line by line. Afterwards `gap` says what was not read, or is None.

    At most max_bytes are read: the end of a plain file, the start of a .gz, which has no other way in.
    """

    def __init__(self, path, max_bytes, stop=lambda: False):
        self.path, self.max_bytes, self.stop = path, max_bytes, stop
        self.gap, self.read, self.headers, self.lines = None, 0, 0, 0

    def __iter__(self):
        raw, st = open_regular(self.path)
        with raw:
            packed = self.path.endswith('.gz')
            first = True
            if packed:
                fh = io.BufferedReader(gzip.GzipFile(fileobj=raw))
            else:
                fh = raw
                if st.st_size > self.max_bytes:
                    fh.seek(st.st_size - self.max_bytes)
                    self.gap = 'only the last %s of %s read' % (size(self.max_bytes), size(st.st_size))
                    first = False
            entry = None
            try:
                while True:
                    if self.read >= self.max_bytes:
                        # A plain file is at its end here, unless it grew meanwhile.
                        if packed and fh.read(1):
                            self.gap = 'only the first %s (unpacked) read' % size(self.max_bytes)
                        break
                    if self.lines % 1000 == 999 and self.stop():
                        self.gap = 'stopped after %s, time limit' % size(self.read)
                        break
                    chunk = fh.readline(MAX_LINE)
                    if not chunk:
                        break
                    self.read += len(chunk)
                    line = chunk
                    while len(chunk) == MAX_LINE and not chunk.endswith(b'\n') and self.read < self.max_bytes:
                        chunk = fh.readline(MAX_LINE)
                        self.read += len(chunk)
                    self.lines += 1
                    if not first:
                        first = True      # the rest of a line that started before the part that is read
                        continue
                    text = line.decode('utf-8', 'replace').rstrip('\r\n')
                    m = HEADER_RE.match(text) if text.startswith('[') else None
                    php = PHP_RE.match(text) if text.startswith('[') and not m else None
                    if m or php:
                        self.headers += 1
                        if entry:
                            yield entry
                        if m:
                            entry = Entry(m.group('ts'), m.group('level'), m.group('msg'))
                        else:
                            fatal = re.search('fatal|Fatal|Parse|Compile|Core', php.group('kind'))
                            entry = Entry(php.group('ts'), 'CRITICAL' if fatal else 'WARNING', php.group('msg'))
                    elif entry and entry.level:
                        entry.add(text)
                    elif text.strip():
                        if entry:
                            yield entry
                        entry = Entry(None, None, text)
            except (OSError, EOFError, gzip.zlib.error) as exc:
                self.gap = 'stopped after %s: %s' % (size(self.read), clean(exc, 80))
            if entry:
                yield entry


def size(count):
    for unit in ('bytes', 'KB', 'MB'):
        if count < 1024:
            return '%d %s' % (count, unit)
        count //= 1024
    return '%d GB' % count


def read_report(path):
    """(message, trace) of a file in var/report. Raises Unreadable, also for a format that is not known."""
    fh, _st = open_regular(path)
    with fh:
        try:
            raw = fh.read(MAX_REPORT + 1)
        except OSError as exc:
            raise Unreadable(exc.strerror or 'cannot read')
    if len(raw) > MAX_REPORT:
        raise Unreadable('larger than %s' % size(MAX_REPORT))
    if raw.startswith(b'a:'):
        parts = serialized_strings(raw)
        if parts:
            return parts
        raise Unreadable('unknown format')
    try:
        data = json.loads(raw.decode('utf-8', 'replace'))
    except (ValueError, RecursionError):
        data = None
    if isinstance(data, list):
        data = {str(i): v for i, v in enumerate(data)}
    if isinstance(data, dict):
        message, trace = data.get('0') or data.get('message'), data.get('1') or data.get('trace') or ''
        data = message if isinstance(message, str) else None
        if data is not None:
            return data, trace if isinstance(trace, str) else ''
    if isinstance(data, str):
        return data, ''
    raise Unreadable('unknown format')


def serialized_strings(raw):
    """The elements 0 and 1 of a PHP-serialized report, which older versions write."""
    out, at = [], raw.find(b'{') + 1
    for index in (b'0', b'1'):
        m = re.compile(rb'i:' + index + rb';s:(\d{1,9}):"').match(raw, at)
        if not m:
            break
        end = m.end() + int(m.group(1))
        out.append(raw[m.end():end].decode('utf-8', 'replace'))
        at = end + 2
    return (out + [''])[:2] if out else None


# --- safe text -----------------------------------------------------------------------------------------

# Not printable as such, but of a visible category: fillers, variation selectors, the combining joiner.
INVISIBLE = set('\u034f\u115f\u1160\u17b4\u17b5\u2800\u3164\uffa0')


def hidden(char):
    """Control, format, private and unassigned characters, line separators, and others that show nothing."""
    return (unicodedata.category(char) in ('Cc', 'Cf', 'Co', 'Cs', 'Cn', 'Zl', 'Zp') or char in INVISIBLE
            or '\ufe00' <= char <= '\ufe0f' or '\u180b' <= char <= '\u180f' or '\U000e0100' <= char <= '\U000e01ef')


def clean(value, limit=200):
    """Text on one line, without characters that could forge or hide output."""
    text = str(value).encode('utf-8', 'replace').decode('utf-8')
    if not (text.isascii() and text.isprintable()):
        text = re.sub(' {2,}', ' ', ''.join(' ' if hidden(char) else char for char in text))
    return text if len(text) <= limit else text[:limit] + '…'


# From here on the text is a data dump, markup or SQL.
DUMP_RE = re.compile(
    r'[{\[]\s*["\'{\[]|\{\s*\w+\s*:|\[\]\s*\[\]|\b(?:Array|Object)\s*\(|\b[aO]:\d+:[{"]|=>'
    r'|</?[A-Za-z!?][^<>]{0,300}(?:>|$)|\bquery was\b'
    r'|\b(?:SELECT\s.{1,2000}?\sFROM|INSERT\s+(?:IGNORE\s+)?INTO|UPDATE\s+\S{1,200}\s+SET|DELETE\s+FROM'
    r'|REPLACE\s+INTO)\b', re.I)
SECRET_RE = re.compile(
    r'\b[\w-]{0,40}(?:passw(?:or)?d|pwd|passphrase|secret|token|api[_ -]?key|access[_ -]?key|private[_ -]?key'
    r'|authorization|auth|bearer|cookie|session(?:[_ -]?id)?|sid|signature|nonce|cvv|cvc|card|iban)[\w-]{0,20}'
    r'(?: (?:number|id|value|key))?["\']?\s*[:=].*|\b(?:Bearer|Basic|Digest)\s+[\w+/=.~-]{6,}.*', re.I)
PERSONAL_RE = re.compile(
    r'\b((?:first|last|middle|full|user|customer|company|shipping|billing)?[_ -]?(?:name|street|city|region|post ?code'
    r'|zip|address|telephone|phone|fax|company|vat(?:[_ -]?id)?|dob|e?mail|user|customer|login|coupon(?:[_ -]?code)?))'
    r'["\']?\s*[:=].*', re.I)      # to the end: a name or an address has commas of its own
AFTER_NOUN_RE = re.compile(
    r'\b((?i:token|session|password|secret|coupon|code|sid|key))\s+(?=\S*[a-z][A-Z]|\S*[A-Z]{2}|\S*\d)[^\s,;]+')
CLASS_RE = re.compile(r'\\?\b[A-Z]\w*(?:\\[A-Z]\w*)+(?:::\$?\w+(?:\(\))?)?|\b[A-Z][A-Za-z]+::\$?[A-Za-z_]+(?:\(\))?'
                      r'|\b[A-Z]\w{1,60}_[A-Z]\w{1,60}::(?:[\w.-]+/)*[\w-]+\.(?:phtml|html|js|css|less)\b')
FIXED_RE = re.compile(r'SQLSTATE\[\w{1,5}\]|\bArgument #\d{1,2}\b|\b(?:utf8mb[34]|sha256|base64)\b')
URL_RE = re.compile(r'\b[A-Za-z][A-Za-z0-9+.-]{1,20}://\S+|\bwww\.\S+')
WORD_RE = re.compile(r'[^\s"\'<>(),;:=\[\]{}]+')
PATH_RE = re.compile(r'(?<![\w/.])(?:[A-Za-z]:)?[/\\]?(?:[\w.~+-]+[/\\])+[\w.~+-]*')
CODE_PATH_RE = re.compile(
    r'(?:^|/)((?:app/(?:code|design|etc)|vendor|lib|generated|setup|pub)/(?:[\w.-]+/)*[\w.-]+'
    r'\.(?:php|phtml|xml|js|less|html|graphqls))$')
CONFIG_PATH_RE = re.compile(r'[a-z_]+(?:/[a-z_]+){1,3}$')
QUERY_RE = re.compile(r'(?<=\w)\?[^\s=]{1,80}=\S*')
IP_RE = re.compile(r'(?<![\w:.])[0-9A-Fa-f:.]{3,45}(?![\w:])')
PAIR_RE = re.compile(r'(?<![\w.-])([\w.\[\]-]{1,60})=(?:"[^"]*"|\'[^\']*\'|[^\s,;&]+)')
QUOTED_RE = re.compile(
    r'(?P<before>\b\w+\s+|\bmodule: ?)?(?:(?<!\w)\'(?P<a>.*?)\'(?!\w)|"(?P<b>[^"]*)"|`(?P<c>[^`]*)`|[“„](?P<d>[^”“]*)[”“]|«(?P<e>[^»]*)»)')
OPEN_QUOTE_RE = re.compile(r'(?:(?<!\w)\'|["`“„«])[^\'"`”»]*$')
# The quoted word after one of these names a part of the program, not a value. Words that also stand before a
# value of a customer, such as "for", "in", "field" or "option", do not belong here.
NOUNS = {'class', 'interface', 'trait', 'enum', 'function', 'method', 'column', 'table', 'property', 'constant',
         'module', 'block', 'template', 'constraint', 'area', 'argument', 'attribute', 'parameter', 'extension',
         'index', 'type', 'theme', 'indexer', 'consumer'}
NAME_RE = re.compile(r'[A-Za-z_$][A-Za-z_.:$-]{0,79}$')
ID_RE = re.compile(r'[A-Za-z0-9_\-+=~.%]{5,}|[A-Za-z+/=]{32,}')
NUMBER_RE = re.compile(r'\d(?:[\d.,:/ -]*\d)?')


@functools.lru_cache(maxsize=4096)
def normalise(text, limit=200):
    """The message with every value replaced, on one line. Equal problems give equal text."""
    s = text.strip().split('\n', 1)[0]
    cut = len(s) > MAX_MESSAGE
    s = s[:MAX_MESSAGE]
    s = re.sub(r'\\{2,}', r'\\', s).replace('\\/', '/').replace('\\"', '"').replace("\\'", "'")
    s = clean(s, MAX_MESSAGE)
    s = re.sub(r'(?:\s(?:\[\]|\{\})){1,2}\s*$', '', s)      # empty context and extra
    if cut:
        s = re.sub(r'\S*$', '…', s)       # half a value would not be recognised
    kept = []

    def keep(value):
        kept.append(value)
        return chr(0xE000 + len(kept) - 1) if len(kept) < 6000 else '…'

    def word(m):
        w = m.group()
        return 'EMAIL' if '@' in w.strip('@') or '%40' in w else w

    def path(m):
        p = m.group().replace('\\', '/')
        code = CODE_PATH_RE.search(p)
        if code:
            return keep(code.group(1))
        if CONFIG_PATH_RE.match(p):
            return m.group()
        return 'PATH' if p.count('/') > 1 or p.startswith('/') else m.group()

    def address(m):
        value = m.group().rstrip('.:')
        try:
            ipaddress.ip_address(value)
        except ValueError:
            return m.group()
        return 'IP' + m.group()[len(value):]

    def quoted(m):
        before = m.group('before') or ''
        inner = next(v for v in m.group('a', 'b', 'c', 'd', 'e') if v is not None)
        protected = re.match('[\ue000-\uf8ff]$', inner)
        noun = before.strip(' :').lower() in NOUNS
        key = before.strip().lower() in ('key', 'offset') and re.search(r'(?:for|array) $', s[:m.start()], re.I)
        return before + keep("'%s'" % (inner if protected or ((noun or key) and NAME_RE.match(inner)) else '…'))

    def identifier(m):
        w = m.group()
        if len(w) >= 32 and not re.search(r'[_.%-]', w):
            return 'ID'
        return 'ID' if re.search(r'\d', w) and re.search('[A-Za-z]', w) else w

    s = FIXED_RE.sub(lambda m: keep(m.group()), s)
    s = CLASS_RE.sub(lambda m: keep(m.group().lstrip('\\')), s)
    dump = DUMP_RE.search(s)
    if dump:
        s = s[:dump.start()] + '…'
    s = URL_RE.sub('URL', s)
    s = WORD_RE.sub(word, s)
    s = SECRET_RE.sub(lambda m: re.split(r'["\']?\s*[:=]|\s', m.group(), maxsplit=1)[0] + ' …', s)
    s = PERSONAL_RE.sub(r'\1 …', s)
    s = PATH_RE.sub(path, s)
    s = QUERY_RE.sub('?…', s)
    s = IP_RE.sub(address, s)
    s = PAIR_RE.sub(r'\1=…', s)
    s = QUOTED_RE.sub(quoted, s)
    s = OPEN_QUOTE_RE.sub("'…", s)
    s = AFTER_NOUN_RE.sub(r'\1 ID', s)
    s = ID_RE.sub(identifier, s)
    s = NUMBER_RE.sub('N', s)
    s = re.sub(r'\s+', ' ', s).strip()
    for _ in range(2):                     # a quoted text can hold a class name
        s = re.sub('[\ue000-\uf8ff]', lambda m: kept[ord(m.group()) - 0xE000], s)
    return s if len(s) <= limit else s[:limit] + '…'
