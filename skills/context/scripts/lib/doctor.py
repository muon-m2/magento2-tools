"""doctor.py — examines the plugin setup of the project in the current directory. Started by doctor.sh."""
import glob
import json
import os
import re
import shutil
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from limited import clean, run, seconds  # noqa: E402

BASELINE = '.claude/m2/doctor-baseline.json'
CACHE = '.claude/.cache/context.json'
M2_JSON = '.claude/m2.json'
LIMIT = seconds()

# Tools of the project: package in composer.lock, what to require, what is lost without it, problem or note.
VENDOR_TOOLS = {
    'phpcs': ('squizlabs/php_codesniffer', 'magento/magento-coding-standard', 'no coding standard check', True),
    'phpstan': ('phpstan/phpstan', 'phpstan/phpstan', 'no type check', True),
    'phpunit': ('phpunit/phpunit', 'phpunit/phpunit', 'generated tests cannot run', True),
    'phpmd': ('phpmd/phpmd', 'phpmd/phpmd', 'lint skips the PHPMD rules', False),
    'rector': ('rector/rector', 'rector/rector', 'upgrade and lint skip Rector', False),
    'psalm': ('vimeo/psalm', 'vimeo/psalm', 'nothing, if you use PHPStan', False),
    'php-cs-fixer': ('friendsofphp/php-cs-fixer', 'friendsofphp/php-cs-fixer', 'lint skips the code style fixes', False),
}
# Programs that the plugin starts on the host: what is lost, how to get it, problem or note.
HOST_TOOLS = {
    'xmllint': ('XML files are not validated', 'Debian and Ubuntu: apt install libxml2-utils. Alpine: apk add '
                'libxml2-utils. macOS has it', True),
    'curl': ('no smoke test of REST, GraphQL and pages', 'install curl', True),
    'composer': ('no check of composer.json, and no audit of dependencies', 'https://getcomposer.org/download/', True),
    'node': ('JavaScript is not checked, and no browser tests', 'https://nodejs.org', False),
    'semgrep': ('security skips the Semgrep rules', 'pipx install semgrep', False),
    'gitleaks': ('security searches for secrets with its own patterns only', 'https://github.com/gitleaks/gitleaks', False),
    'trufflehog': ('nothing, if you use gitleaks', 'https://github.com/trufflesecurity/trufflehog', False),
    'pa11y': ('a11y-audit reads templates only', 'npm install -g pa11y', False),
    'gh': ('release creates no GitHub release', 'https://cli.github.com', False),
}

sections, problems = [], []
home = os.path.expanduser('~')


def section(title):
    sections.append({'title': title, 'lines': []})


def add(level, text, ident=None, fix=None):
    line = {'level': level, 'text': clean(text, 500)}
    if fix:
        line['fix'] = clean(fix, 400)
    if level == 'problem':
        line['id'] = ident
        problems.append(line)
    sections[-1]['lines'].append(line)


def ok(text):
    add('ok', text)


def note(text, fix=None):
    add('note', text, fix=fix)


def problem(ident, text, fix=None):
    add('problem', text, ident, fix)


def report(is_problem, ident, text, fix=None):
    if is_problem:
        problem(ident, text, fix)
    else:
        note(text, fix)


def die(message):
    print(f'FAIL: doctor: {clean(message, 400)}', file=sys.stderr)
    sys.exit(2)


def read_json(path):
    """(document, None) or (None, why not). A document is always an object."""
    try:
        with open(path, encoding='utf-8') as fh:
            data = json.load(fh)
    except (OSError, ValueError, RecursionError) as error:
        return None, clean(error, 160)
    return (data, None) if isinstance(data, dict) else (None, 'it is not a JSON object')


def last_message(text):
    lines = [line for line in text.splitlines() if line.strip()]
    return lines[-1] if lines else 'no message'


def age(since):
    minutes = max(0, int(since / 60))
    if minutes < 120:
        return f'{minutes} min'
    return f'{minutes // 60} h' if minutes < 2880 else f'{minutes // 1440} days'


# --- sections ------------------------------------------------------------------------------------

def project_and_runner(ctx, messages):
    section('Project and runner')
    magento = any(os.path.exists(os.path.join(root, mark)) for root in ('.', 'src', ctx['magento_root'])
                  for mark in ('bin/magento', 'app/etc'))
    if magento:
        if ctx['magento_version']:
            ok(f"Magento {ctx['magento_version']} ({ctx['edition'] or 'edition unknown'}) in {ctx['magento_root']}")
        else:
            note(f"Magento in {ctx['magento_root']}, version unknown: "
                 + (ctx['resolution_source'].get('magento_version') or 'composer.json names no Magento edition'))
    else:
        note('no Magento installation here: no bin/magento and no app/etc',
             'fine for the repository of a single module, else start in the project root')
    kind, why = ctx['runner_kind'], ctx['resolution_source'].get('runner') or 'no reason recorded'
    docker = shutil.which('docker')
    compose = [f for root in ('.', 'src') for f in glob.glob(os.path.join(root, '*compose*.y*ml'))]
    stack, profile = ctx.get('stack'), ctx.get('stack_profile') or {}
    start = profile.get('start') or 'docker compose up -d'
    if kind is None and stack:
        # The PHP of the host is not used for a stack that keeps Magento in its containers.
        problem('runner.none', f'no PHP: {why}', start)
    elif kind is None:
        problem('runner.none', 'no PHP was found: no running PHP container and no php on the host',
                'start the containers of the project, or set php_container in .claude/m2.json, or install PHP')
    else:
        ok(f"runner: {ctx['runner'] or 'php on the host'} ({kind}), because: {why}")
        if ctx['php_version']:
            ok(f"PHP {ctx['php_version']} answers")
        else:
            problem('runner.silent', 'this runner does not start PHP',
                    'check that the container runs and that the command is right')
    if stack:
        stack_lines(ctx, profile, start)
    if kind in (None, 'bare') and compose and not (stack and kind is None):
        problem('runner.compose', f'{os.path.normpath(compose[0])} is here, but no PHP service of it is running or it '
                'was not recognised' + ('' if docker else '. docker is not on the PATH'),
                'docker compose up -d, or set php_container in .claude/m2.json')
    for line in messages.splitlines():
        if line.startswith('WARN: ') and not (stack and kind is None and why in line):
            note(line.split(': ', 2)[-1])
    if ctx['magento_cli']:
        ok(f"Magento CLI: {ctx['magento_cli']}")
    elif magento:
        problem('magento_cli.none', 'no Magento CLI: deploy and debug cannot work',
                'bin/magento and a working PHP are both needed. If vendor/ is empty, run composer install')
    return magento


def stack_lines(ctx, profile, start):
    """What a recognised stack means for the files: which of them the container shares with the host."""
    service, root = profile.get('php_service'), ctx['magento_root']
    ok(f"stack: {ctx['stack']}. {root} is {profile.get('container_root')} in the service {service}")
    synced = profile.get('synced_paths')
    if synced == ['.']:
        ok('shared with the container: the whole Magento root')
    elif synced is not None:
        copy = [f'{profile[key]} <path>' for key in ('sync_to', 'sync_from') if profile.get(key)]
        add('ok', f"shared with the container: {', '.join(synced) or 'nothing'}. Every other file of {root} counts as the "
            'container has it: the host has no copy, or an old one', fix=f"copy to and from it with {' and '.join(copy)}" if copy else None)
    elif ctx['runner_kind'] is not None:
        note(f'the mounts of the service {service} were not read: it is not running, or docker does not answer', start)
    # A fresh install can leave app/code owned by root: then neither the host nor the container user can add a module.
    modules = os.path.join(root, 'app', 'code')
    if os.path.isdir(modules) and not os.access(modules, os.W_OK):
        fixowns = os.path.join('bin', 'fixowns')
        problem('stack.readonly', f'{modules} is not writable for you, so no skill can create or change a module',
                f'run {fixowns} app/code' if os.access(fixowns, os.X_OK) and ctx['runner_kind'] is not None
                else f'make {modules} writable for your user')
    # A user that the image does not have stops every command. Asked in the container itself, without -u.
    argv = (ctx['runner'] or '').split()
    if ctx['runner_kind'] == 'docker-compose' and '-u' in argv[:-1]:
        at = argv.index('-u')
        code, out, err = run(argv[:at] + argv[at + 2:] + ['id', '-u', argv[at + 1]], LIMIT)
        if code == 1 and re.search(r'no such user|unknown user', out + err, re.I):
            problem('runner.user', f'the user "{clean(argv[at + 1], 40)}" of "Docker user:" in CLAUDE.md does not exist in '
                    f'the service {service}, so no command starts there',
                    'remove the line "Docker user:" from CLAUDE.md: this stack needs none')


def composer_lock(root):
    for path in (os.path.join(root, 'composer.lock'), 'composer.lock'):
        if os.path.isfile(path):
            data, _why = read_json(path)
            if data is None:
                return None
            return {p.get('name') for key in ('packages', 'packages-dev') for p in data.get(key) or []
                    if isinstance(p, dict)}
    return None


def tools(ctx):
    section('Tools')
    found, root = ctx['tools'], ctx['magento_root']
    in_runner = ctx['runner_kind'] in ('docker-compose', 'docker-exec', 'custom')
    place, inside = {}, set()
    if in_runner:
        names = ['php', *HOST_TOOLS]
        code, out, _err = run(ctx['runner'].split() + ['sh', '-c', 'for t in "$@"; do command -v "$t" >/dev/null 2>&1 '
                              '&& echo "$t"; done; true', 'sh', *names], LIMIT)
        if code == 0:
            inside = set(out.split()) & set(names)
        elif ctx['php_version']:
            note('the programs in the container could not be listed')

    place['on the host'] = [f'python3 {sys.version.split()[0]}']
    if shutil.which('php'):
        place['on the host'].append('php')
    elif in_runner:
        # composer.json and the themes are read without PHP, and app/etc/config.php by the PHP of the container.
        ok('php is not on the host, and is not needed there: the PHP of the container is used')
    elif not ctx.get('stack'):
        problem('tool.php', 'php is not on the host, and no container runs it. Without PHP no check, no test and no '
                'Magento command runs', 'install the PHP command line on the host, any version from 8.1, or start '
                'the containers of the project')

    lock, missing = composer_lock(root), []
    composer = ctx['composer'] or 'composer'
    profile = ctx.get('stack_profile') or {}
    synced = profile.get('synced_paths')
    # With a stack, vendor/ on the host counts only when the container shares it: else it is an old copy, or
    # absent, and the container was asked.
    host_vendor = not ctx.get('stack') or ctx['runner_kind'] == 'bare' or (isinstance(synced, list) and bool({'.', 'vendor'} & set(synced)))
    have_vendor = any(map(found.get, VENDOR_TOOLS)) or (
        host_vendor and any(os.path.isdir(os.path.join(r, 'vendor')) for r in {root, '.'}))
    if ctx.get('stack') and ctx['runner_kind'] is None and not host_vendor:
        have_vendor = False
        missing.append((False, '', 'vendor/ of this stack is only in the container, which is not running: the tools of '
                        'the project were not looked for', profile.get('start')))
    elif not have_vendor:
        missing.append((True, 'vendor.none', f'the project has no vendor/, so these are missing: {", ".join(VENDOR_TOOLS)}. '
                        'Effect: no coding standard check, no type check, no tests', f'{composer} install, without --no-dev'))
    for name, (package, require, lost, important) in VENDOR_TOOLS.items():
        path = os.path.normpath(os.path.join(root, 'vendor/bin', name))
        if found.get(name):
            where = 'in vendor/bin of the project' if host_vendor and os.path.exists(path) else 'in vendor/bin, only in the container'
            place.setdefault(where, []).append(name)
            continue
        if not have_vendor:
            continue
        if host_vendor and os.path.exists(path):
            why, fix = f'{path} exists but is not executable', f'chmod +x {path}'
        elif lock is not None and package in lock:
            why, fix = 'it is in composer.lock but not installed', f'{composer} install, without --no-dev'
        elif lock is None:
            why, fix = 'vendor/bin does not have it', f'{composer} require --dev {require}'
        else:
            why, fix = 'the project does not require it', f'{composer} require --dev {require}'
        missing.append((important, f'tool.{name}', f'{name} is missing: {why}. Effect: {lost}', fix))
    for name, (lost, fix, important) in HOST_TOOLS.items():
        if found.get(name):
            place['on the host'].append(name)
        elif name == 'composer' and 'composer' in inside:
            missing.append((False, '', 'composer is only in the container. Checks that run on the host skip it', fix))
        else:
            why = 'it is in the container, but the plugin starts it on the host' if name in inside else 'not on the PATH'
            missing.append((important, f'tool.{name}', f'{name} is missing: {why}. Effect: {lost}', fix))
    browser = found.get('headless_browser')
    if browser:
        place['on the host'].append(f'browser through {browser}')
    else:
        missing.append((False, '', 'no headless browser: Playwright or Puppeteer, with its npm module, was not found. '
                        'Effect: admin and storefront tests use curl only', 'npm install playwright'))
    source = ctx['resolution_source'].get('tools.magerun2') or ''
    if found.get('magerun2'):
        text = {'runner: PATH': 'in the container', 'runner: bin': 'in bin/ of the container',
                'runner: vendor/bin': 'in vendor/bin of the project',
                'host: vendor/bin': 'in vendor/bin of the project'}.get(source, 'on the host')
        place.setdefault(text, []).append('magerun2')
        if text == 'on the host' and in_runner:
            note('magerun2 is on the host, the store runs in a container: it may not reach the database')
    else:
        missing.append((False, '', 'magerun2 is missing. Effect: a few extra facts here, in deploy and in debug',
                        'optional: https://github.com/netz98/n98-magerun2'))
    for where, names in place.items():
        ok(f'{where}: {", ".join(names)}')
    for important, ident, text, fix in sorted(missing, key=lambda m: not m[0]):
        report(important, ident, text, fix)


def cache(ctx):
    section('Context cache')
    if not os.path.isfile(CACHE):
        note('there is none yet. The next skill creates it')
        return
    old, why = read_json(CACHE)
    if old is None:
        problem('cache.broken', f'{CACHE} is not readable: {why}', f'delete {CACHE}')
        return
    seconds_old = time.time() - os.path.getmtime(CACHE)
    raw = os.environ.get('M2_CACHE_TTL') or '86400'
    ttl = int(raw) if raw.isdigit() else 86400
    names = {'lock': 'composer.lock', 'json': 'composer.json', 'claude': 'CLAUDE.md', 'm2': M2_JSON,
             'env': 'M2_MAGENTO_ROOT or M2_PHP_CONTAINER', 'stack': 'the Compose files or the PHP container of the stack',
             'doc': 'the plugin version'}

    def parts(doc):
        return dict(p.partition(':')[::2] for p in str(doc.get('cacheKey') or '').split(';'))

    before, now = parts(old), parts(ctx)
    # A cache of an older plugin version has no part for the stack: that is the plugin version alone.
    changed = [text for key, text in names.items() if before.get(key) != now.get(key)
               and not (key == 'stack' and key not in before)]
    text = f'{age(seconds_old)} old'
    if changed:
        note(f'{text}. Changed since: {", ".join(changed)}. The next skill resolves the context again')
    elif ttl and seconds_old > ttl:
        note(f'{text}, over its lifetime of {age(ttl)}. The next skill resolves the context again')
    else:
        ok(f'{text}, no input changed since')
        wrong = [f'{key} was {json.dumps(old.get(key))}, is {json.dumps(ctx[key])}'
                 for key in ('runner', 'runner_kind', 'magento_cli', 'composer', 'php_version') if old.get(key) != ctx[key]]
        had = old.get('tools') if isinstance(old.get('tools'), dict) else {}
        wrong += [f'{name} was {"found" if had.get(name) else "missing"}' for name in ctx['tools']
                  if bool(had.get(name)) != bool(ctx['tools'][name])]
        if wrong:
            problem('cache.outdated', f'skills still use old values: {"; ".join(wrong)}',
                    '/magento2-tools:context --no-cache')


def settings(ctx, context_file, scripts, skills):
    section('Project settings')
    started = len(sections[-1]['lines'])
    if os.path.lexists(M2_JSON):
        data, why = read_json(M2_JSON)
        if data is None:
            problem('m2.json.broken', f'{M2_JSON} is ignored, because it is not valid: {why}', 'correct the file')
        else:
            known = {'php_container', 'magento_root', 'execution_mode'}
            for key in sorted(set(data) - known):
                problem(f'm2.json.{clean(key, 40)}', f'{M2_JSON}: the plugin does not know the key "{clean(key, 40)}", so it '
                        'has no effect', f'allowed: {", ".join(sorted(known))}')
            for key in sorted(known & set(data)):
                if not isinstance(data[key], str):
                    problem(f'm2.json.{key}', f'{M2_JSON}: "{key}" must be a text')
            mode, root, container = data.get('execution_mode'), data.get('magento_root'), data.get('php_container')
            if isinstance(mode, str) and mode not in ('agents', 'inline', 'auto'):
                problem('m2.json.execution_mode', f'{M2_JSON}: execution_mode "{clean(mode, 40)}" has no effect',
                        'use agents, inline or auto')
            if isinstance(root, str) and root and not os.path.isdir(root):
                problem('m2.json.magento_root', f'{M2_JSON}: magento_root "{clean(root, 80)}" is not a folder here')
            if isinstance(container, str) and container and not os.environ.get('M2_PHP_CONTAINER'):
                container_used(ctx, container, f'{M2_JSON}: php_container', 'm2.json.php_container')
            if len(sections[-1]['lines']) == started:
                ok(f'{M2_JSON} is valid')
    if os.environ.get('M2_PHP_CONTAINER'):
        container_used(ctx, os.environ['M2_PHP_CONTAINER'], 'M2_PHP_CONTAINER', 'env.php_container')

    base = '.claude/m2'
    entries = sorted(os.listdir(base)) if os.path.isdir(base) else []
    for entry in entries:
        path = os.path.join(base, entry)
        if entry == 'rules.md':
            if os.path.isfile(path) and os.path.getsize(path):
                ok(f'{path} is there')
            else:
                problem('m2.rules', f'{path} is empty or not a file')
        elif entry == 'templates':
            templates(path, skills)
        elif entry == 'themes':
            themes(path, ctx, context_file, scripts)
        elif entry not in ('waivers.yml', os.path.basename(BASELINE)) and not entry.startswith('.'):
            note(f'{path}: the plugin does not read this')
    used = None
    for path in (os.path.join(ctx['docs_root'], 'findings/waivers.yml'), os.path.join(base, 'waivers.yml')):
        if os.path.isfile(path):
            if used:
                note(f'{path} is not used, because {used} exists')
            else:
                used = path
                waivers(path, scripts)
    if len(sections[-1]['lines']) == started:
        ok('none: no .claude/m2.json, no .claude/m2/ and no waivers')


def container_used(ctx, name, setting, ident):
    why = ctx['resolution_source'].get('runner') or 'nothing was found'
    if ctx['runner_kind'] == 'docker-exec' and (ctx['runner'] or '').split()[-1:] == [name]:
        return
    # The named container is the Compose service itself.
    if ctx['runner_kind'] == 'docker-compose' and why.endswith(f': {name})'):
        return
    problem(ident, f'{setting} "{clean(name, 60)}" is not running, so the runner is now: {why}',
            'start this container or correct its name')


def templates(base, skills):
    good = 0
    for folder, _dirs, files in os.walk(base):
        for file in sorted(files):
            path = os.path.join(folder, file)
            parts = os.path.relpath(path, base).split(os.sep)
            own = os.path.join(skills, parts[0], 'templates')
            if file.startswith('.'):
                continue
            if len(parts) < 2 or not os.path.isdir(own):
                problem(f'm2.templates.{clean(parts[0], 60)}', f'{path} is never used: "{clean(parts[0], 60)}" is no skill '
                        'with templates', f'put it in {base}/<skill>/')
            elif not os.path.isfile(os.path.join(own, *parts[1:])):
                problem(f'm2.templates.{clean("/".join(parts), 100)}', f'{path} is never used: {parts[0]} has no template of '
                        'this name')
            else:
                good += 1
    if good:
        ok(f'{base}/: {good} replaced')


def themes(base, ctx, context_file, scripts):
    files = [f for f in sorted(os.listdir(base)) if f.endswith('.json') and not f.startswith('.')]
    asked = [['--family=' + f[:-5]] for f in files if f[:-5] in ('luma', 'hyva', 'breeze', 'custom')]
    if ctx['theme'].get('frontend'):
        asked.insert(0, [])
    elif not asked:
        note(f'{base}/ was not checked, because the active theme is unknown')
        return
    env = dict(os.environ, CONTEXT_FILE=context_file)
    failures, others = [], None
    for args in asked:
        code, out, err = run(['bash', os.path.join(scripts, 'theme-preset.sh'), *args], LIMIT, env=env)
        if code != 0:
            text = last_message(err).replace('FAIL: theme-preset: ', '') if code else f'no answer in {LIMIT} s'
            if text not in failures:
                failures.append(text)
        else:
            match = re.search(r'Not used, for another theme: (.+)', out)
            others = match.group(1) if match else others
    for text in failures:
        file = re.search(r'themes/([\w.-]+)', text)
        problem(f'm2.themes.{file.group(1).rstrip(":") if file else "check"}', f'theme override: {text}', 'correct the file')
    if not failures:
        ok(f'{base}/ is valid for the active theme' + (f'. Not checked, for another theme: {others}' if others else ''))


def waivers(path, scripts):
    # The library that triage and audit use, so that this page says what they would read.
    program = ('source "$1" && waivers_load "$2" && today="$(date -u +%Y-%m-%d)" && for ((i = 0; i < WAIVER_COUNT; i++)); do '
               'printf "%s\\t%s\\t%s\\t%s\\n" "${WAIVER_FP[$i]}" "${WAIVER_VERDICT[$i]}" "$(waivers_status "${WAIVER_FP[$i]}" "$today")" '
               '"${WAIVER_AUTHOR[$i]:+signed}"; done')
    code, out, _err = run(['bash', '-c', program, '_', os.path.join(scripts, 'waivers-lib.sh'), path], LIMIT)
    if code != 0:
        note(f'{path} was not checked: the waiver reader failed')
        return
    rows = [line.split('\t') for line in out.splitlines() if line.count('\t') == 3]
    if not rows:
        with open(path, encoding='utf-8', errors='replace') as fh:
            if re.search(r'^\s*-\s', fh.read(), re.M):
                problem('waivers.broken', f'{path}: no waiver could be read', 'each entry starts with "- fingerprint:"')
            else:
                ok(f'{path} has no waivers')
        return
    # Without a reason or an author the reader also loses the date on which the waiver ends.
    bad = [fp for fp, verdict, _state, signed in rows if not re.fullmatch(r'[0-9a-f]{64}', fp) or not signed
           or verdict not in ('false-positive', 'accepted-risk', 'wont-fix')]
    expired = sum(row[2] == 'expired' for row in rows)
    if bad:
        problem('waivers.entries', f'{path}: {len(bad)} of {len(rows)} entries have a wrong fingerprint or verdict, or no reason or author, first: '
                f'{clean(sorted(bad)[0], 20)}', 'copy the fingerprint from a report. Verdict: false-positive, accepted-risk '
                'or wont-fix')
    else:
        ok(f'{path}: {len(rows)} waivers')
    if expired:
        note(f'{path}: {expired} expired, so these findings are reported again')


RUN = '20260101T000000Z-fix-000000'   # of the sample for run-tracker.sh


def hooks(plugin, work):
    section('Hooks')
    folder = os.path.join(plugin, 'hooks')
    data, why = read_json(os.path.join(folder, 'hooks.json'))
    if data is None:
        problem('hooks.json', f'hooks.json of the plugin is not readable: {why}', 'install the plugin again')
        return
    listed = sorted(set(re.findall(r'hooks/([\w.-]+\.sh)', json.dumps(data))))
    shop = os.path.join(work, 'shop')
    os.makedirs(os.path.join(shop, 'app/etc'))
    transcript = os.path.join(work, 'transcript.jsonl')
    with open(transcript, 'w', encoding='utf-8') as fh:
        fh.write('{"type":"assistant","message":{"usage":{"input_tokens":5000}}}\n')

    def write_to(path):
        return json.dumps({'hook_event_name': 'PreToolUse', 'tool_name': 'Write', 'cwd': shop,
                           'tool_input': {'file_path': os.path.join(shop, path)}})

    prompt = json.dumps({'hook_event_name': 'UserPromptSubmit', 'prompt': '/magento2-tools:review Acme_Demo',
                         'transcript_path': transcript})
    os.makedirs(os.path.join(shop, '.docs/runs'))
    with open(os.path.join(shop, '.docs/runs', RUN + '.json'), 'w', encoding='utf-8') as fh:
        json.dump({'schemaVersion': '1.1', 'runId': RUN, 'skill': 'fix', 'outcome': 'running', 'phases': []}, fh)
    run_transcript = os.path.join(work, 'run.jsonl')
    with open(run_transcript, 'w', encoding='utf-8') as fh:
        fh.write(json.dumps({'type': 'assistant', 'message': {'content': [
            {'type': 'tool_use', 'id': 't1', 'name': 'Bash', 'input': {
                'command': f'DOCS_ROOT=.docs bash run-manifest.sh phase {RUN} 1 started'}}]}}) + '\n')
    compacted = json.dumps({'hook_event_name': 'SessionStart', 'source': 'compact', 'cwd': shop,
                            'transcript_path': run_transcript})
    samples = {   # input, exit code, text in stdout
        'guard-docs-path.sh': ('blocks reports in the wrong folder', [(write_to('app/code/.docs/a.md'), 2, ''),
                                                                      (write_to('.docs/a.md'), 0, '')]),
        'context-budget.sh': ('warns in a long conversation', [(prompt, 0, 'systemMessage')]),
        'run-tracker.sh': ('names the open run after a compaction', [(compacted, 0, RUN), (prompt, 0, '')]),
    }
    env = dict(os.environ, CLAUDE_PROJECT_DIR=shop, MAGENTO2_TOOLS_CTX_WARN='1000')
    for name in listed:
        path = os.path.join(folder, name)
        ident = f'hook.{name[:-3]}'
        if not os.path.isfile(path):
            problem(ident, f'{name} is missing', 'install the plugin again')
        elif name not in samples:
            note(f'{name} is there. This page has no sample input for it, so it was not started')
        else:
            use, tries = samples[name]
            for stdin, want, text in tries:
                code, out, err = run(['bash', path], 10, stdin=stdin, env=env, cwd=shop)
                if code != want or text not in out:
                    result = 'did not finish in 10 s' if code is None else f'gave exit code {code} instead of {want}' \
                        if code != want else 'gave no warning'
                    problem(ident, f'{name} does not work: with sample input it {result}. {clean(err, 120)}',
                            'install the plugin again')
                    break
            else:
                ok(f'{name} works: {use}')
    if os.environ.get('MAGENTO2_TOOLS_CTX_WARN', '').strip() == '0':
        note('context-budget.sh is switched off here: MAGENTO2_TOOLS_CTX_WARN is 0')
    note('this shows that the scripts work, not that Claude Code has loaded them. /hooks lists the loaded ones')


def store(ctx, context_file, scripts):
    """What magerun2 finds in the installation. Extra information, never a problem."""
    if not (ctx['tools'].get('magerun2') and ctx['magento_cli']):
        return
    section('Store check by magerun2 (sys:check)')
    code, out, err = run(['bash', os.path.join(scripts, 'magerun.sh'), '--json', 'sys:check'], LIMIT + 10,
                         env=dict(os.environ, CONTEXT_FILE=context_file))
    if code != 0:
        note(f'no result: {last_message(err).replace("FAIL: magerun: ", "")}')
        return
    rows = json.loads(out)
    bad = [r for r in rows if r.get('Result') in ('error', 'warning')]
    good = sum(r.get('Result') == 'ok' for r in rows)
    ok(f'{good} checks passed, {len(bad)} not')
    for row in bad[:8]:
        note(f"{clean(row.get('Group'), 30)}: {clean(row.get('Message'), 200)}")
    if len(bad) > 8:
        note(f'{len(bad) - 8} more: magerun.sh sys:check')


# --- page ----------------------------------------------------------------------------------------

def read_baseline():
    if not os.path.lexists(BASELINE):
        return None
    data, why = read_json(BASELINE)
    issues = data.get('issues') if data else None
    if not isinstance(issues, list) or not all(isinstance(i, dict) and isinstance(i.get('id'), str) for i in issues):
        die(f'{BASELINE} is broken: {why or "it has no list of issues"}. Correct it, or delete it and run --baseline again')
    return [i['id'] for i in issues]


def write_baseline():
    document = {'schemaVersion': '1.0', 'writtenAt': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
                'issues': [{'id': p['id'], 'text': p['text']} for p in sorted(problems, key=lambda p: p['id'])]}
    temporary = f'{BASELINE}.tmp.{os.getpid()}'
    try:
        os.makedirs(os.path.dirname(BASELINE), exist_ok=True)
        with open(temporary, 'w', encoding='utf-8') as fh:
            json.dump(document, fh, indent=2, ensure_ascii=False)
            fh.write('\n')
        os.replace(temporary, BASELINE)
    except OSError as error:
        die(f'cannot write {BASELINE}: {error}')


def main(plugin, version, form, mode):
    plugin = os.path.realpath(plugin)
    skills = os.path.join(plugin, 'skills')
    scripts = os.path.join(skills, 'context/scripts')
    known = None if mode == 'baseline' else read_baseline()
    with tempfile.TemporaryDirectory(prefix='m2-doctor.') as work:
        limit = max(LIMIT, 120)   # the resolver starts several programs, some of them in the container
        code, out, err = run(['bash', os.path.join(scripts, 'resolve-context.sh'), '--no-write'], limit)
        if code != 0:
            reason = last_message(err) if code else f'it took more than {limit} seconds, does Docker answer?'
            die(f'the context could not be resolved: {reason}')
        context_file = os.path.join(work, 'context.json')
        with open(context_file, 'w', encoding='utf-8') as fh:
            fh.write(out)
        ctx, why = read_json(context_file)
        if ctx is None:
            die(f'the resolver printed no context document: {why}')
        project_and_runner(ctx, err)
        tools(ctx)
        cache(ctx)
        settings(ctx, context_file, scripts, skills)
        hooks(plugin, work)
        store(ctx, context_file, scripts)

    ids = {p['id'] for p in problems}
    for p in problems:
        p['known'] = p['id'] in (known or [])
    new = [p for p in problems if not p['known']]
    gone = sorted(set(known or []) - ids)
    if mode == 'baseline':
        write_baseline()

    if form == 'json':
        print(json.dumps({'schemaVersion': '1.0', 'pluginVersion': version, 'complete': True, 'sections': sections,
                          'problems': problems, 'newProblems': [p['id'] for p in new],
                          'baseline': {'file': BASELINE if known is not None else None, 'noLongerSeen': gone}},
                         indent=2))
    else:
        where = os.getcwd()
        if where.startswith(home + os.sep):
            where = '~' + where[len(home):]
        print(f'magento2-tools {version}, checked {clean(where, 300)}')
        for part in sections:
            print(f'\n{part["title"]}')
            for line in part['lines']:
                mark = {'ok': 'ok', 'note': 'note'}.get(line['level'], 'known' if line.get('known') else 'PROBLEM')
                print(f'  {mark:8}{line["text"]}')
                if line.get('fix'):
                    print(f'          -> {line["fix"]}')
        print(f'\nProblems: {len(problems)}' + (f', {len(new)} new' if known is not None else ''))
        if gone:
            print(f'In the baseline but not seen now: {", ".join(clean(g, 80) for g in gone)}. Run --baseline again to drop them')
        if mode == 'baseline':
            print(f'Written to {BASELINE}. Commit it, so that CI knows these problems')
    if mode == 'check' and new:
        print(f'FAIL: doctor: new problems: {", ".join(p["id"] for p in new)}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(*sys.argv[1:5]))
