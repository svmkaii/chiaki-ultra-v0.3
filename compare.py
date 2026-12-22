#!/usr/bin/env python3
"""Summarize local Chiaki Ultra benchmark reports."""
import argparse
import json
import math
from pathlib import Path
import statistics
import sys

METRICS = ('bitrateMbps', 'loss', 'queueDepth', 'pendingMs', 'dropped', 'lost')


def percentile(values, p):
    return sorted(values)[max(0, math.ceil(len(values) * p) - 1)]


def summarize(report):
    if not isinstance(report, dict):
        raise ValueError('Expected a JSON object')
    if type(report.get('schema')) is not int or report['schema'] != 1:
        raise ValueError('Unsupported schema')
    samples = report.get('samples')
    if not isinstance(samples, list) or len(samples) != 60:
        raise ValueError('Expected 60 samples')

    for index, row in enumerate(samples, start=1):
        if not isinstance(row, dict):
            raise ValueError(f'Invalid sample {index}')
        for key in METRICS:
            value = row.get(key)
            if type(value) not in (int, float) or not math.isfinite(value) or value < 0:
                raise ValueError(f'Invalid {key} in sample {index}')

    def mean(key):
        return statistics.mean(row[key] for row in samples)

    def delta(key):
        values = [row[key] for row in samples]
        if all(previous <= current for previous, current in zip(values, values[1:])):
            return values[-1] - values[0]
        return None

    return {
        'rate': mean('bitrateMbps'),
        'loss': 100 * mean('loss'),
        'queue': mean('queueDepth'),
        'pending_p95': percentile([row['pendingMs'] for row in samples], .95),
        'drop_delta': delta('dropped'),
        'lost_delta': delta('lost'),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('path', nargs='+', type=Path)
    args = parser.parse_args()
    failed = False
    for path in args.path:
        files = sorted(path.glob('*.json')) if path.is_dir() else [path]
        if not files:
            print(f'{path}: aucun rapport JSON', file=sys.stderr)
            failed = True
        for file in files:
            try:
                report = json.loads(file.read_text(encoding='utf-8'))
                stats = summarize(report)
                config = report.get('config')
                if not isinstance(config, dict):
                    raise ValueError('Expected a config object')
                rounded = {key: round(value, 3) if value is not None else None
                           for key, value in stats.items()}
                config_json = json.dumps(config, ensure_ascii=False, sort_keys=True, allow_nan=False)
                stats_json = json.dumps(rounded, allow_nan=False)
                print(file.name)
                print(' ', config_json)
                print(' ', stats_json)
            except (OSError, ValueError, OverflowError) as error:
                print(f'{file}: {error}', file=sys.stderr)
                failed = True
    print('pending_p95 indique l’âge de l’image en attente, en millisecondes.')
    return int(failed)


if __name__ == '__main__':
    raise SystemExit(main())
