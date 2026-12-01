#!/usr/bin/env python3
"""Regenerate Dart interfaces from the snapshot exported from the robot."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'lib/generated/robot_interfaces'


def resolve_service_name_collisions(source):
    """Keep ROS wire names and nested message types unchanged."""
    counts = Counter(re.findall(r'^final class (\w+) implements', source, re.M))
    renamed = {}
    pattern = re.compile(r'^final class (\w+) implements RosMessage \{.*?^\}', re.M | re.S)

    def rename_class(match):
        old = match.group(1)
        block = match.group(0)
        wire = re.search(r"String get rosType => '([^']+)'", block)
        if counts[old] < 2 or not wire:
            return block
        service = re.fullmatch(r'(.+)/msg/(.+)_(Request|Response)', wire.group(1))
        if not service:
            return block
        new = old.removesuffix(service.group(3)) + 'Service' + service.group(3)
        renamed[wire.group(1)] = (old, new)
        block = re.sub(r'^final class ' + old + r'\b', 'final class ' + new, block, flags=re.M)
        block = re.sub(r'^(  (?:const )?)' + old + r'(?=\()', r'\g<1>' + new, block, flags=re.M)
        block = block.replace('factory ' + old + '.fromJson', 'factory ' + new + '.fromJson')
        block = re.sub(r'(factory ' + new + r'\.fromJson.*?=>\s*)' + old + r'\(', r'\g<1>' + new + '(', block, flags=re.S)
        block = block.replace('other is ' + old, 'other is ' + new)
        block = block.replace("=> '" + old + '(', "=> '" + new + '(')
        return block

    source = pattern.sub(rename_class, source)

    def rename_registration(match):
        block = match.group(0)
        for wire, (old, new) in renamed.items():
            package, _, interface = wire.partition('/msg/')
            service = interface.rsplit('_', 1)[0]
            if "rosType: '" + wire + "'" in block or "serviceType: '" + package + '/srv/' + service + "'" in block:
                block = re.sub(r'\b' + old + r'\b', new, block)
        return block

    source = re.sub(r'(?:MessageRegistry|ServiceRegistry)\.register\(.*?\);', rename_registration, source, flags=re.S)
    duplicates = [name for name, count in Counter(re.findall(r'^final class (\w+) implements', source, re.M)).items() if count > 1]
    if duplicates:
        raise ValueError('Unresolved Dart type names: ' + ', '.join(duplicates))
    return source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dart', default=shutil.which('dart') or 'dart')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='primebot-interfaces-') as directory:
        snapshot = Path(directory)
        with tarfile.open(ROOT / 'tool/robot_interfaces_source.tar.gz') as archive:
            for member in archive.getmembers():
                if not member.isfile():
                    continue
                destination = snapshot / member.name
                if not destination.resolve().is_relative_to(snapshot.resolve()):
                    raise ValueError('Unsafe snapshot path')
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(archive.extractfile(member).read())
        metadata = json.loads((snapshot / 'robot_interfaces.json').read_text())
        subprocess.run([args.dart, 'run', 'ros2_client:generate', '-s', str(snapshot), '-o', str(OUTPUT), *metadata['custom_packages']], cwd=ROOT, check=True)
        for file in OUTPUT.glob('*.dart'):
            source = resolve_service_name_collisions(file.read_text())
            source = re.sub(r'//   dart run ros2_client:generate --package \w+', '//   python3 tool/regenerate_robot_interfaces.py', source)
            source = source.replace('// GENERATED CODE - DO NOT EDIT BY HAND.', '// GENERATED CODE - DO NOT EDIT BY HAND.\n// ignore_for_file: prefer_const_constructors', 1)
            file.write_text(source)
        subprocess.run([args.dart, 'format', str(OUTPUT)], cwd=ROOT, check=True)


if __name__ == '__main__':
    main()
