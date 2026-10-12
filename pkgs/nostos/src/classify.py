#!/usr/bin/env python3
"""Segment a nostos recording into talk / song / commercial chapters.

Usage: classify.py <input.mp3> <fingerprint-corpus-dir>
Prints a JSON array of {"title", "start", "end"} (seconds) to stdout.

Approach: run voice-activity detection over the whole file to get a first-pass
Talk/Song split. That split alone can't find commercials - this station's ads
often contain music, so an ad can land on either side of the speech/music
line same as real talk or a real song. What actually identifies a commercial
is repetition: every segment gets fingerprinted and checked against a rolling
corpus of fingerprints from prior days, and a match becomes "Commercial"
regardless of what the VAD split originally called it - ad breaks air the
same clip verbatim across days, talk and songs don't repeat like that.
"""

import base64
import json
import subprocess
import sys
import tempfile
import time
import wave
from collections import Counter
from pathlib import Path

import acoustid
import chromaprint
from pysilero_vad import SileroVoiceActivityDetector

SAMPLE_RATE = 16000
BYTES_PER_SAMPLE = 2  # s16le mono
SPEECH_THRESHOLD = 0.5
MERGE_GAP_SECONDS = 3.0  # bridge brief VAD flickers instead of fragmenting a segment
MIN_SEGMENT_SECONDS = 8.0  # below this, a segment is VAD noise, not a real chapter boundary -
# vocals inside a song routinely get flagged as "speech" between instrumental
# stretches, which without this fragments one continuous song into a dense
# cluster of tiny alternating Talk/Song slivers instead of one chapter.
MIN_SONG_SECONDS = 60  # shorter non-speech stretches are stings/jingles/talk-over-music, not real songs
MIN_FINGERPRINT_SECONDS = 3.5  # fpcalc needs ~3s of audio to produce a fingerprint at all
CORPUS_MAX_AGE_DAYS = 30
FINGERPRINT_WINDOW_SECONDS = 30.0  # fingerprint fixed windows, not whole variable-length
# segments - a Talk/Song segment can run many minutes, and comparing two long
# fingerprints can score a false match on shared filler (e.g. a jingle bed
# reused under different ad copy) without the actual content matching. Fixed
# windows bound any single match to ~30s and also catch an ad embedded inside
# an otherwise-real long Talk block, which whole-segment fingerprinting missed.

# A 30s window doesn't line up with an ad's actual start/end - VAD boundaries
# differ day to day, so the same ad ends up at a different offset with
# different surrounding talk/music padding each time it's captured. Measured
# empirically against real recordings: the same clip embedded at a different
# offset in two differently-padded windows scores ~0.5-0.6 (not the ~0.95+ a
# clean aligned match would get), while genuinely unrelated content scores
# ~0.0 - so the threshold has to sit well below "confident identical audio"
# to catch real repeats at all, while still clearing the noise floor.
FINGERPRINT_MATCH_THRESHOLD = 0.3
# Prefilter bar before paying for a full compare_fingerprints call: how many
# raw 32-bit sub-fingerprint values two windows must share to be worth
# checking at all. Measured: unrelated content shares 0; a real match under
# realistic windowing shared 35/221 in testing. Kept well below that as a
# safety margin - false candidates here just cost one extra compare_fingerprints
# call, not a wrong answer, since the real threshold is enforced below.
MIN_SHARED_RAW_VALUES = 10


def decode_to_pcm(mp3_path):
    proc = subprocess.run(
        [
            "ffmpeg",
            "-nostdin",
            "-v",
            "error",
            "-i",
            str(mp3_path),
            "-f",
            "s16le",
            "-ac",
            "1",
            "-ar",
            str(SAMPLE_RATE),
            "-",
        ],
        capture_output=True,
        check=True,
    )
    return proc.stdout


def vad_segments(pcm_bytes):
    """Returns a list of [is_speech, start_seconds, end_seconds]."""
    vad = SileroVoiceActivityDetector()
    chunk_bytes = vad.chunk_bytes()
    seconds_per_chunk = vad.chunk_samples() / SAMPLE_RATE

    flags = []
    for offset in range(0, len(pcm_bytes) - chunk_bytes + 1, chunk_bytes):
        chunk = pcm_bytes[offset : offset + chunk_bytes]
        flags.append(vad(chunk) >= SPEECH_THRESHOLD)

    if not flags:
        return []

    raw = []
    start_idx = 0
    for i in range(1, len(flags) + 1):
        if i == len(flags) or flags[i] != flags[start_idx]:
            raw.append([flags[start_idx], start_idx * seconds_per_chunk, i * seconds_per_chunk])
            start_idx = i

    merged = [raw[0]]
    for is_speech, start, end in raw[1:]:
        prev = merged[-1]
        if end - start < MERGE_GAP_SECONDS or is_speech == prev[0]:
            prev[2] = end
        else:
            merged.append([is_speech, start, end])
    return collapse_short_segments(merged)


def collapse_short_segments(segments):
    """Repeatedly folds any segment under MIN_SEGMENT_SECONDS into whichever
    neighbor is longer, adopting that neighbor's label. Catches the flicker
    MERGE_GAP_SECONDS doesn't: a run of several short alternating segments
    (each individually below the gap threshold apart) still fragments a
    single song without this second pass.
    """
    segments = [list(s) for s in segments]
    changed = True
    while changed and len(segments) > 1:
        changed = False
        for i, (_, start, end) in enumerate(segments):
            if end - start >= MIN_SEGMENT_SECONDS:
                continue
            prev_len = segments[i - 1][2] - segments[i - 1][1] if i > 0 else -1
            next_len = segments[i + 1][2] - segments[i + 1][1] if i < len(segments) - 1 else -1
            if prev_len < 0 and next_len < 0:
                break  # only segment left - nothing to fold into
            if next_len > prev_len:
                segments[i + 1][1] = start
            else:
                segments[i - 1][2] = end
            del segments[i]
            changed = True
            break  # restart the scan since the list just mutated
    return coalesce_adjacent(segments)


def coalesce_adjacent(segments):
    """Folding a short segment into a neighbor can leave two same-label
    segments touching (the segment that used to separate them is gone) -
    merge those back into one."""
    out = [segments[0]]
    for is_speech, start, end in segments[1:]:
        if is_speech == out[-1][0]:
            out[-1][2] = end
        else:
            out.append([is_speech, start, end])
    return out


def demote_short_songs(segments):
    """A non-speech stretch under MIN_SONG_SECONDS is a jingle, sting, or
    talk-over-music bed, not a real song - relabel it as speech so it folds
    into the surrounding Talk instead of showing up as its own chapter."""
    for seg in segments:
        if not seg[0] and seg[2] - seg[1] < MIN_SONG_SECONDS:
            seg[0] = True
    return coalesce_adjacent(segments)


class Corpus:
    """Rolling corpus of previously-seen fingerprints, with an inverted
    index (raw 32-bit sub-fingerprint value -> entries containing it) so
    matching a new window doesn't mean a full compare_fingerprints call
    against every entry - only against the handful that already share a
    meaningful number of raw values with the candidate.
    """

    def __init__(self, corpus_dir):
        self.dir = corpus_dir
        self.dir.mkdir(parents=True, exist_ok=True)
        self.entries = {}  # path -> (duration, fingerprint_bytes)
        self.index = {}  # raw value -> list[path]

        cutoff = time.time() - CORPUS_MAX_AGE_DAYS * 86400
        for f in self.dir.glob("*.json"):
            if f.stat().st_mtime < cutoff:
                f.unlink()
                continue
            data = json.loads(f.read_text())
            fingerprint = base64.b64decode(data["fingerprint"])
            self._index(f, data["duration"], fingerprint)

    def _index(self, path, duration, fingerprint):
        self.entries[path] = (duration, fingerprint)
        raw_values, _algo = chromaprint.decode_fingerprint(fingerprint, base64=True)
        for value in set(raw_values):
            self.index.setdefault(value, []).append(path)

    def find_match(self, duration, fingerprint):
        raw_values, _algo = chromaprint.decode_fingerprint(fingerprint, base64=True)
        tally = Counter()
        for value in set(raw_values):
            for path in self.index.get(value, ()):
                tally[path] += 1

        for path, shared in tally.most_common():
            if shared < MIN_SHARED_RAW_VALUES:
                break
            other_duration, other_fp = self.entries[path]
            if acoustid.compare_fingerprints((duration, fingerprint), (other_duration, other_fp)) >= FINGERPRINT_MATCH_THRESHOLD:
                path.touch()  # refresh mtime so a still-recurring ad doesn't age out
                return path
        return None

    def add(self, duration, fingerprint):
        path = self.dir / f"{int(time.time() * 1000)}.json"
        path.write_text(
            json.dumps({"duration": duration, "fingerprint": base64.b64encode(fingerprint).decode("ascii")})
        )
        self._index(path, duration, fingerprint)


def fingerprint_segment(pcm_bytes, start, end):
    start_byte = int(start * SAMPLE_RATE) * BYTES_PER_SAMPLE
    end_byte = int(end * SAMPLE_RATE) * BYTES_PER_SAMPLE
    segment_pcm = pcm_bytes[start_byte:end_byte]

    # acoustid.fingerprint() needs its ctypes chromaprint bindings, which
    # depend on libchromaprint.so being on LD_LIBRARY_PATH - fingerprint_file
    # with force_fpcalc instead shells out to the fpcalc binary, which only
    # needs to be on PATH. Write the segment to a temp wav since fpcalc reads
    # from a file, not raw PCM.
    with tempfile.NamedTemporaryFile(suffix=".wav") as tmp:
        with wave.open(tmp.name, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(BYTES_PER_SAMPLE)
            w.setframerate(SAMPLE_RATE)
            w.writeframes(segment_pcm)
        duration, fp = acoustid.fingerprint_file(tmp.name, force_fpcalc=True)
    return duration, fp


def append_chapter(chapters, title, start, end):
    """Extends the last chapter if it's the same title and touching, else
    appends a new one - keeps consecutive same-title windows as one chapter
    instead of a run of many 30s slivers."""
    if chapters and chapters[-1]["title"] == title and chapters[-1]["end"] == start:
        chapters[-1]["end"] = end
    else:
        chapters.append({"title": title, "start": start, "end": end})


def main():
    mp3_path = Path(sys.argv[1])
    corpus_dir = Path(sys.argv[2])

    pcm = decode_to_pcm(mp3_path)
    segments = demote_short_songs(vad_segments(pcm))
    corpus = Corpus(corpus_dir)

    chapters = []
    for is_speech, seg_start, seg_end in segments:
        default_title = "Talk" if is_speech else "Song"
        pos = seg_start
        while pos < seg_end:
            win_end = min(pos + FINGERPRINT_WINDOW_SECONDS, seg_end)

            # fpcalc refuses to fingerprint anything shorter than ~3s ("Empty
            # fingerprint", exit 2) - too short to be worth its own chapter,
            # so fold this tail window into whatever precedes it.
            if win_end - pos < MIN_FINGERPRINT_SECONDS:
                if chapters and chapters[-1]["end"] == pos:
                    chapters[-1]["end"] = win_end
                else:
                    chapters.append({"title": default_title, "start": pos, "end": win_end})
                pos = win_end
                continue

            duration, fingerprint = fingerprint_segment(pcm, pos, win_end)
            if corpus.find_match(duration, fingerprint) is not None:
                title = "Commercial"
            else:
                title = default_title
                # Only save genuinely new content - a fingerprint that
                # already matched doesn't need a duplicate entry, which is
                # what kept blowing up corpus size day over day.
                corpus.add(duration, fingerprint)
            append_chapter(chapters, title, pos, win_end)
            pos = win_end

    json.dump(chapters, sys.stdout)


if __name__ == "__main__":
    main()
