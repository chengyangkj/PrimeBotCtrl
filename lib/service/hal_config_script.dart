import 'rosbridge_install_script.dart';
import 'dart:convert';

/// Standard-library-only parser. It deliberately rejects ambiguous YAML rather
/// than serializing the entire device configuration or guessing a model.
const halConfigurationPython = r'''
import base64, contextlib, datetime, fcntl, hashlib, json, os, pathlib, re, stat, sys, tempfile, uuid

TOPIC = '/aima/hal/joint/state'
REQUIRED = ['iceoryx', 'ros2']

def digest(data):
    return hashlib.sha256(data).hexdigest()

def hardware(root):
    version = (root / 'data/info/hardware_version').read_text().strip()
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9_.-]{0,63}', version):
        raise ValueError('Unsupported hardware_version; no configuration was changed')
    return version

def robot_series(root):
    series = (root / 'data/info/series').read_text().strip().upper()
    model_prefix(series)
    return series

def scalar(value):
    value = value.strip()
    if len(value) >= 2 and value[0] in "\"'" and value[-1] == value[0]:
        value = value[1:-1]
    if not re.fullmatch(r'[A-Za-z0-9_.-]+', value) and not placeholder(value):
        raise ValueError('Unsupported backend syntax; no configuration was changed')
    return value

def placeholder(value):
    # Recognize the YAML token without evaluating shell/environment expressions.
    return re.fullmatch(r'\$\{[A-Za-z_][A-Za-z0-9_]*\}', value) is not None

def draft(data):
    text = data.decode('utf-8')
    lines = text.splitlines(keepends=True)
    matches = []
    for i, line in enumerate(lines):
        match = re.match(r'^( *)- +topic_name: *(["\x27]?)(/aima/hal/joint/state)\2 *(?:#.*)?(?:\r?\n)?$', line)
        if match:
            matches.append((i, len(match.group(1))))
    # Count all mentions of topic_name, including formats this editor cannot handle.
    mentions = [line for line in lines if re.search(r'\btopic_name\s*:', line) and TOPIC in line and not line.lstrip().startswith('#')]
    if len(matches) != 1 or len(mentions) != 1:
        raise ValueError('Expected exactly one topic entry in the documented YAML format')
    start, indent = matches[0]
    # A copied example inside a YAML literal block is not a real topic mapping.
    for i in range(start):
        if not re.match(r'^ *[^#].*:\s*[|>][0-9+-]*\s*(?:#.*)?$', lines[i].rstrip()):
            continue
        block_indent = len(lines[i]) - len(lines[i].lstrip(' '))
        inside = True
        for line in lines[i + 1:start + 1]:
            if not line.strip(): continue
            if len(line) - len(line.lstrip(' ')) <= block_indent:
                inside = False
                break
        if inside:
            raise ValueError('Topic entry is inside a YAML literal block')
    end = len(lines)
    for i in range(start + 1, len(lines)):
        stripped = lines[i].strip()
        if not stripped or stripped.startswith('#'):
            continue
        if '\t' in lines[i][:len(lines[i]) - len(lines[i].lstrip())]:
            raise ValueError('Tab indentation is not supported')
        depth = len(lines[i]) - len(lines[i].lstrip(' '))
        if depth <= indent:
            end = i
            break
    if sum(len(line) for line in lines[start:end]) > 16384:
        raise ValueError('Topic entry is too large to review safely')
    field_indent = indent + 2
    if any(re.match(r'^' + ' ' * field_indent + r'<<\s*:', line) for line in lines[start + 1:end]):
        raise ValueError('Merged YAML topic entries are not supported')
    field = re.compile(r'^' + ' ' * field_indent + r'enable_backends: *(.*?) *(?:\r?\n)?$')
    fields = [(i, field.match(lines[i])) for i in range(start + 1, end) if field.match(lines[i])]
    field_mentions = [line for line in lines[start + 1:end] if re.match(r'^' + ' ' * field_indent + r'["\x27]?enable_backends["\x27]?\s*:', line)]
    if len(field_mentions) != len(fields):
        raise ValueError('Unsupported quoted enable_backends key')
    if len(fields) > 1:
        raise ValueError('Duplicate enable_backends entries')
    newline = '\r\n' if '\r\n' in text else '\n'
    backends = []
    replaced_placeholders = []
    replacement = list(lines)
    if not fields:
        insert = [' ' * field_indent + 'enable_backends:' + newline]
        insert += [' ' * (field_indent + 2) + '- ' + name + newline for name in REQUIRED]
        if not replacement[start].endswith(('\n', '\r')):
            replacement[start] += newline
        replacement[start + 1:start + 1] = insert
    else:
        index, match = fields[0]
        raw = match.group(1).strip()
        value = raw.split('#', 1)[0].strip()
        comment = ' #' + raw.split('#', 1)[1] if '#' in raw else ''
        if value:
            if not (value.startswith('[') and value.endswith(']')):
                raise ValueError('Unsupported enable_backends value')
            backends = [scalar(item) for item in value[1:-1].split(',') if item.strip()]
            replaced_placeholders = [name for name in backends if placeholder(name)]
            explicit = [name for name in backends if not placeholder(name)]
            new = explicit + [name for name in REQUIRED if name not in explicit]
            if new != backends:
                replacement[index:index + 1] = [' ' * field_indent + 'enable_backends:' + comment + newline] + [
                    ' ' * (field_indent + 2) + '- ' + name + newline for name in new]
        else:
            insert_at = index + 1
            list_indent = None
            placeholder_items = []
            for i in range(index + 1, end):
                stripped = lines[i].strip()
                if not stripped or stripped.startswith('#'):
                    continue
                depth = len(lines[i]) - len(lines[i].lstrip(' '))
                # YAML permits indentless sequences, but only actual '-' items.
                if depth < field_indent or (depth == field_indent and not stripped.startswith('- ')):
                    break
                item = re.fullmatch(r'( *)- +(.+?)(?:\r?\n)?', lines[i])
                if not item:
                    raise ValueError('Unsupported backend list structure')
                depth = len(item.group(1))
                if list_indent is not None and depth != list_indent:
                    raise ValueError('Inconsistent backend indentation')
                list_indent = depth
                backend = scalar(item.group(2).split('#', 1)[0])
                backends.append(backend)
                if placeholder(backend):
                    placeholder_items.append(i)
                    replaced_placeholders.append(backend)
                insert_at = i + 1
            additions = [name for name in REQUIRED if name not in backends]
            if placeholder_items:
                # Replace only this topic's placeholder entries, retaining other
                # explicit backends and comments. Other topics keep their variables.
                for i in reversed(placeholder_items):
                    comment = lines[i].split('#', 1)[1].rstrip('\r\n') if '#' in lines[i] else None
                    insert = [' ' * list_indent + '#' + comment + newline] if comment is not None else []
                    if i == placeholder_items[0]:
                        insert += [' ' * list_indent + '- ' + name + newline for name in additions]
                    replacement[i:i + 1] = insert
            elif additions:
                if not replacement[insert_at - 1].endswith(('\n', '\r')):
                    replacement[insert_at - 1] += newline
                replacement[insert_at:insert_at] = [
                    ' ' * (list_indent if list_indent is not None else field_indent + 2) + '- ' + name + newline for name in additions]
    updated = ''.join(replacement).encode('utf-8')
    # Review only the topic block. Everything before/after it remains byte-identical.
    tail_count = len(lines) - end
    updated_end = len(replacement) - tail_count
    return dict(before=''.join(lines[start:end]), after=''.join(replacement[start:updated_end]),
                start_line=start + 1,
                backends=backends, additions=[name for name in REQUIRED if name not in backends],
                replaced_placeholders=replaced_placeholders,
                digest=digest(data), updated_digest=digest(updated), changed=updated != data), updated

def model_prefix(series):
    series = series.strip().upper()
    match = re.fullmatch(r'(Q1|T1|QD1)(?:[-_ .][A-Z0-9_. -]+)?', series)
    if not match:
        raise ValueError('Robot series is not confirmed as Q1/T1/QD1; no configuration was changed')
    return match.group(1).lower()

def startup_mapping(root, version, series):
    launcher = root / 'software/device_manager/bin/em_run.sh'
    if not launcher.is_file(): return None
    if launcher.stat().st_size > 128 * 1024:
        raise ValueError('HAL launcher is too large to inspect safely')
    text = launcher.read_text()
    begin = re.search(r'(?m)^\s*(?:declare[ \t]+-[A-Za-z]+[ \t]+)?CFG_MAP[ \t]*=[ \t]*\(', text)
    if not begin: return None
    end = re.search(r'(?m)^[ \t]*\)[ \t]*(?:#.*)?$', text[begin.end():])
    if not end: raise ValueError('Unrecognized HAL CFG_MAP structure')
    block = text[begin.end():begin.end() + end.start()]
    key = series + ':' + version
    matches = []
    for line in block.splitlines():
        line = line.strip()
        if not line or line.startswith('#'): continue
        entry = re.fullmatch(r"""\[\s*(["'])([^"']+)\1\s*\]\s*=\s*(["'])([^"']+)\3\s*(?:#.*)?""", line)
        if not entry:
            raise ValueError('Unsupported dynamic HAL CFG_MAP entry; no configuration was changed')
        if entry.group(2) == key: matches.append(entry.group(4))
    if len(matches) != 1:
        raise ValueError('HAL launcher must define exactly one CFG_MAP entry for ' + key)
    raw = pathlib.Path(matches[0])
    path = raw if raw.is_absolute() else launcher.parent / raw
    cfg = root / 'software/device_manager/bin/cfg'
    if path.is_symlink() or path.resolve().parent != cfg.resolve() or path.suffix != '.yaml':
        raise ValueError('HAL launcher config path is outside the expected configuration directory')
    if not path.is_file():
        raise ValueError('HAL launcher configuration file does not exist: ' + str(path))
    return path.resolve(), 'em_run.sh CFG_MAP[' + key + ']'

def config_candidates(root, version, series):
    cfg = root / 'software/device_manager/bin/cfg'
    if not cfg.is_dir():
        raise ValueError('HAL configuration directory not found; check the small-board address')
    mapped = startup_mapping(root, version, series)
    if mapped is not None:
        return [mapped[0]], mapped[1]
    prefix = model_prefix(series)
    candidates = sorted(path for path in cfg.glob('*_' + version + '_config.yaml') if path.name.startswith(prefix + '_'))
    if not candidates:
        raise ValueError('No configuration matches robot series ' + series + ' and hardware_version ' + version)
    if len(candidates) > 32:
        raise ValueError('Too many matching configuration files')
    return candidates, 'series + hardware_version filename match'

def paths(root, version, series):
    return config_candidates(root, version, series)[0]

def inspect_hal(root=pathlib.Path('/robot')):
    series = robot_series(root)
    version = hardware(root)
    plans = []
    candidates, source = config_candidates(root, version, series)
    for path in candidates:
        if path.is_symlink() or not path.is_file() or path.stat().st_size > 2 * 1024 * 1024:
            continue
        try:
            plan, _ = draft(path.read_bytes())
            plans.append(dict(plan, path=str(path), config_source=source))
        except (ValueError, UnicodeError) as error:
            plans.append(dict(path=str(path), error=str(error)))
    if not plans:
        raise ValueError('No regular matching HAL configuration file is available')
    return dict(robot_series=series, hardware_version=version, plans=plans)

def apply_hal(path, expected, expected_updated, version, series, root=pathlib.Path('/robot')):
    if robot_series(root) != series:
        raise ValueError('Robot series changed; inspect again before applying')
    if hardware(root) != version:
        raise ValueError('Hardware version changed; inspect again before applying')
    path = pathlib.Path(path)
    allowed = paths(root, version, series)
    if path not in allowed or path.is_symlink() or path.resolve().parent != (root / 'software/device_manager/bin/cfg').resolve():
        raise ValueError('Configuration path no longer matches the inspected hardware')
    with path.open('r+b') as source:
        fcntl.flock(source, fcntl.LOCK_EX | fcntl.LOCK_NB)
        metadata = os.fstat(source.fileno())
        data = source.read(2 * 1024 * 1024 + 1)
        if len(data) > 2 * 1024 * 1024 or not stat.S_ISREG(metadata.st_mode):
            raise ValueError('Unsupported configuration file')
        if digest(data) != expected:
            raise ValueError('Configuration changed since inspection; review the new changes first')
        plan, updated = draft(data)
        if digest(updated) != expected_updated:
            raise ValueError('The proposed changes no longer match the confirmed preview')
        if updated == data:
            return dict(changed=False, path=str(path), backup=None)
        backup = str(path) + '.primebot-' + datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '.bak'
        backup_fd = os.open(backup, os.O_WRONLY | os.O_CREAT | os.O_EXCL, stat.S_IMODE(metadata.st_mode))
        with os.fdopen(backup_fd, 'wb') as target:
            target.write(data)
            os.fchmod(target.fileno(), stat.S_IMODE(metadata.st_mode))
            os.fchown(target.fileno(), metadata.st_uid, metadata.st_gid)
            target.flush()
            os.fsync(target.fileno())
        fd, pending = tempfile.mkstemp(prefix='.primebot-hal-', dir=str(path.parent))
        try:
            with os.fdopen(fd, 'wb') as target:
                target.write(updated)
                os.fchmod(target.fileno(), stat.S_IMODE(metadata.st_mode))
                os.fchown(target.fileno(), metadata.st_uid, metadata.st_gid)
                target.flush()
                os.fsync(target.fileno())
            current = path.stat()
            if (current.st_dev, current.st_ino) != (metadata.st_dev, metadata.st_ino) or digest(path.read_bytes()) != expected:
                raise ValueError('Configuration changed during backup; no changes applied')
            os.replace(pending, path)
            directory = os.open(str(path.parent), os.O_RDONLY)
            try: os.fsync(directory)
            finally: os.close(directory)
        finally:
            if os.path.exists(pending): os.unlink(pending)
        return dict(changed=True, path=str(path), backup=backup)

def cfg_directory(root):
    cfg = (root / 'software/device_manager/bin/cfg').resolve()
    if not cfg.is_dir(): raise ValueError('HAL configuration directory not found')
    return cfg

def config_name(name):
    return re.fullmatch(r'(?:q1|t1)_[A-Za-z0-9_.-]+_config\.yaml', name, re.I) is not None

def all_configs(root):
    result = []
    for path in sorted(cfg_directory(root).iterdir()):
        if not config_name(path.name): continue
        if path.is_symlink() or not path.is_file():
            raise ValueError('Unsupported configuration path: ' + str(path))
        if path.stat().st_size > 2 * 1024 * 1024:
            raise ValueError('Configuration is too large: ' + str(path))
        result.append(path)
    if not result or len(result) > 32:
        raise ValueError('Expected 1 to 32 Q1/T1 configuration files')
    return result

def atomic_bytes(path, data, metadata=None):
    fd, pending = tempfile.mkstemp(prefix='.primebot-pending-', dir=str(path.parent))
    try:
        with os.fdopen(fd, 'wb') as target:
            target.write(data)
            os.fchmod(target.fileno(), stat.S_IMODE(metadata.st_mode) if metadata else 0o600)
            if metadata: os.fchown(target.fileno(), metadata.st_uid, metadata.st_gid)
            target.flush()
            os.fsync(target.fileno())
        os.replace(pending, path)
        directory = os.open(str(path.parent), os.O_RDONLY)
        try: os.fsync(directory)
        finally: os.close(directory)
    finally:
        if os.path.exists(pending): os.unlink(pending)

def save_manifest(cfg, record):
    path = cfg / ('.primebot-hal-' + record['id'] + '.json')
    atomic_bytes(path, json.dumps(record, ensure_ascii=False, indent=2).encode())

def manifests(root):
    cfg = cfg_directory(root)
    records = []
    for path in sorted(cfg.glob('.primebot-hal-*.json'), reverse=True):
        if path.is_symlink() or path.stat().st_size > 256 * 1024:
            raise ValueError('Unsupported HAL change record: ' + path.name)
        record = json.loads(path.read_text())
        identifier = record.get('id', '')
        if not re.fullmatch(r'[0-9TZa-f-]+', identifier) or path.name != '.primebot-hal-' + identifier + '.json':
            raise ValueError('Invalid HAL change record identity')
        if record.get('version') != 1 or record.get('topic') != TOPIC:
            raise ValueError('Unsupported HAL change record version')
        files = record.get('files', [])
        if not isinstance(files, list) or len(files) > 32:
            raise ValueError('Invalid HAL change record file list')
        names = set()
        for item in files:
            name, backup = item.get('name', ''), item.get('backup', '')
            valid_backup = backup == name + '.primebot-hal-' + identifier + '.bak'
            if record.get('legacy') is True:
                valid_backup = re.fullmatch(re.escape(name) + r'\.primebot-[0-9TZ]+\.bak', backup) is not None
            if not config_name(name) or name in names or not valid_backup:
                raise ValueError('Invalid HAL backup path in change record')
            names.add(name)
            for key in ['before_digest', 'after_digest']:
                if not re.fullmatch(r'[0-9a-f]{64}', item.get(key, '')):
                    raise ValueError('Invalid HAL backup digest')
        if record.get('status') in ['prepared', 'applied', 'recovery_needed']:
            records.append(record)
    return records

def rollback_records(root):
    yield from manifests(root)
    cfg = cfg_directory(root)
    newest = {}
    for path in sorted(cfg.glob('*.yaml.primebot-*.bak')):
        match = re.fullmatch(r'(.+_config\.yaml)\.primebot-([0-9TZ]+)\.bak', path.name)
        if match and config_name(match.group(1)): newest[match.group(1)] = path
    files = []
    for name, backup in newest.items():
        current = cfg / name
        if backup.is_symlink() or current.is_symlink() or backup.stat().st_size > 2 * 1024 * 1024:
            raise ValueError('Unsupported legacy HAL backup')
        original, data = backup.read_bytes(), current.read_bytes()
        if data == original: continue
        expected = draft(original)[1]
        if digest(data) != digest(expected):
            raise ValueError('Legacy configuration changed outside the app; rollback stopped: ' + name)
        files.append(dict(name=name, backup=backup.name, before_digest=digest(original), after_digest=digest(expected)))
    if files:
        identifier = 'legacy-' + digest(json.dumps(files, sort_keys=True).encode())[:16]
        yield dict(version=1, id=identifier, topic=TOPIC, status='applied', files=files, legacy=True)

def rollback_inspection(root=pathlib.Path('/robot')):
    cfg = cfg_directory(root)
    for record in rollback_records(root):
        plans = []
        for item in record['files']:
            path, backup = cfg / item['name'], cfg / item['backup']
            if path.is_symlink() or backup.is_symlink() or not path.is_file() or not backup.is_file():
                raise ValueError('HAL rollback file or backup is missing: ' + item['name'])
            if path.stat().st_size > 2 * 1024 * 1024 or backup.stat().st_size > 2 * 1024 * 1024:
                raise ValueError('HAL rollback file is too large')
            data, original = path.read_bytes(), backup.read_bytes()
            if digest(original) != item['before_digest']:
                raise ValueError('HAL backup changed: ' + item['backup'])
            if digest(draft(original)[1]) != item['after_digest']:
                raise ValueError('Backup does not match recorded HAL-only changes: ' + item['name'])
            if digest(data) not in [item['before_digest'], item['after_digest']]:
                raise ValueError('Configuration changed outside the app; rollback stopped: ' + item['name'])
            if digest(data) == item['before_digest']: continue
            before, _ = draft(data)
            after, _ = draft(original)
            plans.append(dict(path=str(path), before=before['before'], after=after['before'],
                start_line=before['start_line'], digest=digest(data), updated_digest=digest(original),
                changed=True, additions=[], replaced_placeholders=[],
                config_source='Backup: ' + item['backup']))
        if plans:
            return dict(available=True, batch_id=record['id'], robot_series=robot_series(root),
                hardware_version=hardware(root), plans=plans, files=record['files'])
    return dict(available=False, plans=[])

def inspect_all_hal(root=pathlib.Path('/robot')):
    series, version = robot_series(root), hardware(root)
    plans = []
    for path in all_configs(root):
        try:
            plan, _ = draft(path.read_bytes())
            plans.append(dict(plan, path=str(path), config_source='All Q1/T1 configurations; hardware minor versions ignored'))
        except (ValueError, UnicodeError) as error:
            plans.append(dict(path=str(path), error=str(error)))
    rollback, rollback_error = dict(available=False), ''
    try: rollback = rollback_inspection(root)
    except (ValueError, OSError) as error: rollback_error = str(error)
    return dict(robot_series=series, hardware_version=version, plans=plans,
        rollback_available=rollback['available'], rollback_batch_id=rollback.get('batch_id'), rollback_error=rollback_error)

def verify_preview(expected, actual):
    entries = expected.get('plans', [])
    provided = {entry['path']: entry for entry in entries}
    current = {entry['path']: entry for entry in actual['plans']}
    if len(provided) != len(entries) or set(provided) != set(current):
        raise ValueError('Configuration file list changed; review all diffs again')
    if expected.get('series') != actual['robot_series'] or expected.get('hardware_version') != actual['hardware_version']:
        raise ValueError('Robot identity changed; inspect again')
    for path, entry in current.items():
        if 'error' in entry: raise ValueError(entry['error'])
        if any(provided[path].get(key) != entry[key] for key in ['digest', 'updated_digest']):
            raise ValueError('Configuration changed since inspection: ' + path)

def transaction_write(changes):
    written = []
    try:
        for path, before, after, metadata in changes:
            if digest(path.read_bytes()) != digest(before):
                raise ValueError('Configuration changed before write: ' + path.name)
        for path, before, after, metadata in changes:
            if digest(path.read_bytes()) != digest(before):
                raise ValueError('Configuration changed during batch write: ' + path.name)
            written.append((path, before, after, metadata))
            atomic_bytes(path, after, metadata)
    except Exception as error:
        recovered = True
        for path, before, after, metadata in reversed(written):
            try:
                current = digest(path.read_bytes())
                if current == digest(before): continue
                if current != digest(after):
                    raise ValueError('Concurrent change prevents automatic recovery')
                atomic_bytes(path, before, metadata)
            except Exception: recovered = False
        raise ValueError(str(error) + ('; batch changes restored' if recovered else '; backup recovery required'))

def apply_batch(payload, root=pathlib.Path('/robot')):
    actual = inspect_all_hal(root)
    verify_preview(payload, actual)
    cfg = cfg_directory(root)
    with contextlib.ExitStack() as stack:
        changes = []
        for plan in actual['plans']:
            path = pathlib.Path(plan['path'])
            stream = stack.enter_context(path.open('r+b'))
            fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
            data = stream.read()
            if digest(data) != plan['digest']: raise ValueError('Configuration changed before backup: ' + path.name)
            updated = draft(data)[1]
            if digest(updated) != plan['updated_digest']: raise ValueError('Confirmed diff changed')
            if data != updated: changes.append((path, data, updated, os.fstat(stream.fileno())))
        if not changes: return dict(changed=False, files=[], batch_id=None)
        identifier = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '-' + uuid.uuid4().hex[:8]
        record = dict(version=1, id=identifier, topic=TOPIC, status='prepared',
            created_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
            robot_series=actual['robot_series'], hardware_version=actual['hardware_version'], files=[])
        for path, data, updated, metadata in changes:
            backup = path.name + '.primebot-hal-' + identifier + '.bak'
            fd = os.open(str(cfg / backup), os.O_WRONLY | os.O_CREAT | os.O_EXCL, stat.S_IMODE(metadata.st_mode))
            with os.fdopen(fd, 'wb') as target:
                target.write(data)
                os.fchmod(target.fileno(), stat.S_IMODE(metadata.st_mode))
                os.fchown(target.fileno(), metadata.st_uid, metadata.st_gid)
                target.flush(); os.fsync(target.fileno())
            record['files'].append(dict(name=path.name, backup=backup,
                before_digest=digest(data), after_digest=digest(updated)))
        save_manifest(cfg, record)
        try:
            transaction_write(changes)
            record['status'] = 'applied'
            save_manifest(cfg, record)
        except Exception:
            record['status'] = 'recovery_needed'
            save_manifest(cfg, record)
            raise
        return dict(changed=True, batch_id=identifier, manifest=str(cfg / ('.primebot-hal-' + identifier + '.json')),
            files=[dict(path=str(cfg / item['name']), backup=str(cfg / item['backup'])) for item in record['files']])

def rollback_batch(payload, root=pathlib.Path('/robot')):
    actual = rollback_inspection(root)
    if not actual['available'] or actual['batch_id'] != payload.get('batch_id'):
        raise ValueError('Rollback batch changed; inspect backups again')
    verify_preview(payload, actual)
    cfg = cfg_directory(root)
    record = next(record for record in rollback_records(root) if record['id'] == actual['batch_id'])
    lookup = {item['name']: item for item in record['files']}
    with contextlib.ExitStack() as stack:
        changes = []
        for plan in actual['plans']:
            path = pathlib.Path(plan['path'])
            stream = stack.enter_context(path.open('r+b'))
            fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
            data = stream.read()
            original = (cfg / lookup[path.name]['backup']).read_bytes()
            if digest(data) != plan['digest'] or digest(original) != plan['updated_digest']:
                raise ValueError('Rollback diff changed; inspect backups again')
            changes.append((path, data, original, os.fstat(stream.fileno())))
        transaction_write(changes)
        record['status'] = 'rolled_back'
        record['rolled_back_at'] = datetime.datetime.now(datetime.timezone.utc).isoformat()
        if record.get('legacy'):
            record['source_batch'] = record['id']
            record['id'] = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ') + '-' + uuid.uuid4().hex[:8]
        save_manifest(cfg, record)
    return dict(changed=True, batch_id=record['id'], manifest=str(cfg / ('.primebot-hal-' + record['id'] + '.json')),
        files=[dict(path=str(path), backup=str(cfg / lookup[path.name]['backup'])) for path, _, _, _ in changes])

if __name__ == '__main__':
    try:
        if sys.argv[1] == 'inspect' and len(sys.argv) == 2:
            result = inspect_all_hal()
        elif sys.argv[1] == 'inspect-rollback' and len(sys.argv) == 2:
            result = rollback_inspection()
        elif sys.argv[1] in ['apply-batch', 'rollback-batch'] and len(sys.argv) == 3:
            payload = json.loads(base64.b64decode(sys.argv[2]))
            result = apply_batch(payload) if sys.argv[1] == 'apply-batch' else rollback_batch(payload)
        elif sys.argv[1] == 'apply' and len(sys.argv) == 7:
            result = apply_hal(*sys.argv[2:])
        else:
            raise ValueError('Unsupported HAL operation')
        print('PRIMEBOT_CHECK_JSON:' + json.dumps(result, ensure_ascii=False))
    except Exception as error:
        print('PRIMEBOT_CHECK_JSON:' + json.dumps(dict(error=str(error)), ensure_ascii=False))
        sys.exit(1)
''';

String buildHalInspectScript() =>
    "set -e\npython3 - inspect <<'PRIMEBOT_HAL_PY'\n$halConfigurationPython\nPRIMEBOT_HAL_PY\n";

String buildHalRollbackInspectScript() =>
    "set -e\npython3 - inspect-rollback <<'PRIMEBOT_HAL_PY'\n$halConfigurationPython\nPRIMEBOT_HAL_PY\n";

String buildHalBatchScript(String operation, Map<String, dynamic> payload) {
  if (!['apply-batch', 'rollback-batch'].contains(operation))
    throw ArgumentError('Invalid HAL operation');
  final encoded = base64Encode(utf8.encode(jsonEncode(payload)));
  return "set -e\npython3 - $operation ${shellQuote(encoded)} <<'PRIMEBOT_HAL_PY'\n$halConfigurationPython\nPRIMEBOT_HAL_PY\n";
}

String buildHalApplyScript({
  required String path,
  required String digest,
  required String updatedDigest,
  required String hardwareVersion,
  required String series,
}) =>
    "set -e\npython3 - apply ${shellQuote(path)} ${shellQuote(digest)} "
    "${shellQuote(updatedDigest)} ${shellQuote(hardwareVersion)} ${shellQuote(series)} <<'PRIMEBOT_HAL_PY'\n"
    "$halConfigurationPython\nPRIMEBOT_HAL_PY\n";
