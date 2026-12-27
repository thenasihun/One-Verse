# Do a recording and a set of ayah timings belong together? For each ayah end but the last, how far it is from the
# nearest pause in the recording. Run it before a surah gets QUL's timings in timings.json, and again if Quran.com changes
# a file. Needs ffmpeg; Python 3.9 or later, nothing to install.
#
#   python3 tool/qul/check_timings.py <QUL folder of qul install> <QUL slug> <Quran.com reciter id> <surah>...
#   python3 tool/qul/check_timings.py build/qul abdur-rahman-as-sudais 3 3 5 28
#
# Prints, for QUL's timings and for Quran.com's own: the share of ayah ends within half a second of a pause, the median
# and the worst distance. A good match is 0.97 or more; a recording that changed after it was timed is far lower. The ends
# that are not in a pause are listed: a reciter who joins two ayahs without stopping makes one, which is fine.
import json, os, re, statistics, subprocess, sys, tempfile, urllib.request

UA = {'User-Agent': 'OneVerse/2.0 (timing check)'}
FRAME = 0.02  # seconds of sound per loudness value


def quran_com(reciter, surah):
    url = f'https://api.qurancdn.com/api/qdc/audio/reciters/{reciter}/audio_files?chapter={surah}&segments=true'
    f = json.load(urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60))['audio_files'][0]
    return f['audio_url'], sorted((int(v['verse_key'].split(':')[1]), v['timestamp_to']) for v in f['verse_timings'])


def pauses(path):
    # The loudness of every 20 ms. A mosque's echo never falls to silence, so a pause is quiet for this recording: below
    # its 15th percentile plus 3 dB, for 120 ms or more, after smoothing over 100 ms.
    out = subprocess.run(['ffmpeg', '-hide_banner', '-nostats', '-i', path, '-af',
                          'aresample=8000,asetnsamples=n=160:p=0,astats=metadata=1:reset=1,'
                          'ametadata=print:key=lavfi.astats.Overall.RMS_level:file=-', '-f', 'null', '-'],
                         capture_output=True, text=True, check=True).stdout
    db = [float(x) if x not in ('-inf', 'inf', 'nan') else -120.0 for x in re.findall(r'RMS_level=(\S+)', out)]
    smooth = [sum(db[max(0, i - 2):i + 3]) / len(db[max(0, i - 2):i + 3]) for i in range(len(db))]
    quiet = sorted(smooth)[int(len(smooth) * 0.15)] + 3
    found, i = [], 0
    while i < len(smooth):
        j = i
        while j < len(smooth) and smooth[j] < quiet:
            j += 1
        if j - i >= 6:
            found.append((i * FRAME, j * FRAME))
        i = max(j, i + 1)
    return found


def distance(t, found):
    best = float('inf')
    for a, b in found:
        if a - 0.05 <= t <= b + 0.05:
            return 0.0
        best = min(best, abs(t - a), abs(t - b))
    return best


def report(name, ends, found):
    d = [(distance(ms / 1000, found), ayah) for ayah, ms in ends[:-1]]
    if not d:
        return f'{name}: one ayah, nothing to check'
    near = sum(x <= 0.5 for x, _ in d) / len(d)
    off = ', '.join(f'{a} ({x:.1f} s)' for x, a in sorted(d, reverse=True) if x > 0.5)
    return (f'{name}: {near:.3f} within 0.5 s, median {statistics.median(x for x, _ in d):.2f} s, '
            f'worst {max(x for x, _ in d):.2f} s' + (f'\n    ends not in a pause: {off}' if off else ''))


def main(folder, slug, reciter, *surahs):
    lock = json.load(open(os.path.join(folder, 'qul.lock')))['resources'][slug]
    segments = json.load(open(os.path.join(folder, os.path.dirname(lock['local_path']), 'segments.json')))
    with tempfile.TemporaryDirectory() as tmp:
        for surah in surahs:
            url, theirs = quran_com(reciter, surah)
            path = os.path.join(tmp, f'{surah}.mp3')
            subprocess.run(['curl', '-sfL', '-A', UA['User-Agent'], '-o', path, url], check=True)
            ours = sorted((int(k.split(':')[1]), v['timestamp_to']) for k, v in segments.items() if k.split(':')[0] == surah)
            found = pauses(path)
            print(f'Surah {surah}, {url}')
            print('  ' + report('QUL', ours, found))
            print('  ' + report('Quran.com', theirs, found))


if __name__ == '__main__':
    if len(sys.argv) < 5:
        sys.exit(__doc__ if __doc__ else 'check_timings.py <QUL folder> <QUL slug> <Quran.com reciter id> <surah>...')
    main(*sys.argv[1:])
