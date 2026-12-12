#!/usr/bin/env python3
"""Report where Slowth appears in App Store search for a fixed set of queries.

The public iTunes Search API returns up to 200 apps per query. Its order follows
App Store search closely for the first results, but it is not the store's own
ranking: use the positions as a trend, and compare runs made the same way.
Run it before and after a metadata change; `--csv` appends dated rows.
"""
import argparse
import csv
import datetime
import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

APP_ID = 6764140763
ENDPOINT = 'https://itunes.apple.com/search'
LIMIT = 200
# (storefront, query). Keep this list stable so that runs stay comparable.
QUERIES = [
    ('us', 'block reels'), ('us', 'reels blocker'), ('us', 'block shorts'), ('us', 'shorts blocker'),
    ('us', 'block instagram reels'), ('us', 'block youtube shorts'), ('us', 'hide reels'),
    ('us', 'no reels'), ('us', 'stop doomscrolling'), ('us', 'doomscrolling blocker'),
    ('us', 'feed blocker'), ('us', 'short video blocker'),
    ('gb', 'block reels'), ('gb', 'block shorts'), ('ca', 'block reels'), ('au', 'block reels'),
    ('in', 'block reels'), ('de', 'reels blockieren'), ('de', 'shorts blocker'),
    ('fr', 'bloquer reels'), ('es', 'bloquear reels'), ('mx', 'bloquear reels'),
    ('br', 'bloquear reels'), ('it', 'bloccare reels'), ('nl', 'reels blokkeren'),
    ('pl', 'blokada rolek'), ('tr', 'reels engelle'), ('se', 'blockera reels'),
    ('ru', 'блокировка рилс'), ('ru', 'блокировка шортс'), ('jp', 'リール ブロック'),
    ('jp', 'ショート ブロック'), ('kr', '릴스 차단'), ('kr', '쇼츠 차단'),
    ('id', 'blokir reels'), ('tw', '封鎖 Reels'),
    # Added after the first run on 12 December 2026; append new queries at the end.
    ('us', 'block tiktok'), ('us', 'instagram reels blocker'),
]


def search_url(country, term):
    query = urllib.parse.urlencode({'term': term, 'country': country, 'entity': 'software', 'limit': LIMIT})
    return f'{ENDPOINT}?{query}'


def fetch(country, term, timeout=30):
    request = urllib.request.Request(search_url(country, term), headers={'User-Agent': 'slowth-search-rank/1'})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.load(response)


def summarize(payload, app_id=APP_ID, leaders=3):
    """Return (position or None, result count, names of the first apps)."""
    results = payload.get('results', [])
    position = next((index for index, app in enumerate(results, 1) if app.get('trackId') == app_id), None)
    return position, len(results), [str(app.get('trackName', '')) for app in results[:leaders]]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--csv', metavar='PATH', help='append date, storefront, query, position and result count')
    parser.add_argument('--delay', type=float, default=3.0,
                        help='seconds between requests; the API allows about 20 per minute')
    args = parser.parse_args(argv)
    today = datetime.date.today().isoformat()
    rows = []
    for index, (country, term) in enumerate(QUERIES):
        if index:
            time.sleep(args.delay)
        try:
            position, count, leaders = summarize(fetch(country, term))
        except (OSError, ValueError) as error:
            print(f'{country:2}  {term}: request failed ({error})', file=sys.stderr)
            continue
        rows.append([today, country, term, position or '', count])
        shown = f'#{position}' if position else f'not in first {count}'
        print(f'{country:2}  {term:24} {shown:20} {"; ".join(leaders)}')
    if args.csv and rows:
        Path(args.csv).parent.mkdir(parents=True, exist_ok=True)
        with open(args.csv, 'a', newline='', encoding='utf-8') as stream:
            csv.writer(stream).writerows(rows)
    return 0 if rows else 1


if __name__ == '__main__':
    sys.exit(main())
