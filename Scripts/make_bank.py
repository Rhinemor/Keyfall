#!/usr/bin/env python3
"""Build a portable General MIDI subset of MuseScore General 0.2 (MIT).

Preserve presets, loops, stereo links, global zones, modulators and attribution.
Split by instrument group to avoid reading the entire bank for each sampler.
The two GM effects families and non-GM banks are not part of this app.
"""
from pathlib import Path
import hashlib
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Resources' / 'Banks'
SOURCE = ROOT / '.build' / 'bank' / 'MuseScore_General.sf2'
SOURCE_HASH = 'ee51d2c4b1525e70f19a45909c4fd7a2e26d91d115fa89dbf5a6bc413d8b9bf3'
SIZES = dict(phdr=38, pbag=4, pmod=10, pgen=4, inst=22, ibag=4, imod=10, igen=4, shdr=46)


def chunk(tag, data):
    return tag.encode('ascii') + struct.pack('<I', len(data)) + data + (b'\0' if len(data) % 2 else b'')


def parts(blob):
    off = 0
    while off < len(blob):
        tag, size = struct.unpack_from('<4sI', blob, off)
        off += 8
        assert off + size <= len(blob)
        yield tag.decode('ascii'), blob[off:off+size]
        off += size + size % 2


def word(record, offset=0):
    return struct.unpack_from('<H', record, offset)[0]


def update(record, offset, n):
    return record[:offset] + struct.pack('<H', n) + record[offset+2:]


def extract(inputs, info, pcm, presets):
    out = {k: [] for k in SIZES}

    def zones(prefix, ident):
        headers, first = ('phdr', 24) if prefix == 'p' else ('inst', 20)
        bags = inputs[prefix + 'bag']
        for b in range(word(inputs[headers][ident], first), word(inputs[headers][ident+1], first)):
            yield (inputs[prefix + 'gen'][word(bags[b]):word(bags[b+1])],
                   inputs[prefix + 'mod'][word(bags[b],2):word(bags[b+1],2)])

    def links(prefix, ids, opcode):
        return {word(g,2) for index in ids for gens, _ in zones(prefix, index) for g in gens if word(g) == opcode}

    def transfer(prefix, ids, mapping, opcode):
        headers, first = ('phdr', 24) if prefix == 'p' else ('inst', 20)
        bags, gens, mods = (out[prefix + tag] for tag in ('bag','gen','mod'))
        for ident in ids:
            out[headers].append(update(inputs[headers][ident], first, len(bags)))
            for gen, mod in zones(prefix, ident):
                bags.append(struct.pack('<HH', len(gens), len(mods)))
                mods.extend(mod)
                for record in gen:
                    if word(record) == opcode:
                        record = update(record, 2, mapping[word(record, 2)])
                    gens.append(record)
        out[headers].append(update(inputs[headers][-1], first, len(bags)))
        bags.append(struct.pack('<HH', len(gens), len(mods)))
        gens.append(bytes(4))
        mods.append(bytes(10))

    inst = sorted(links('p', presets, 41))
    sample_ids = links('i', inst, 53)
    for i in list(sample_ids):
        h = inputs['shdr'][i]
        if word(h, 44) & 14:
            sample_ids.add(word(h, 42))
    samples = sorted(sample_ids)
    sample_map = {s: n for n, s in enumerate(samples)}
    transfer('p', presets, {s: n for n, s in enumerate(inst)}, 41)
    transfer('i', inst, sample_map, 53)
    data = bytearray()
    for ident in samples:
        h = bytearray(inputs['shdr'][ident])
        start, end, loop1, loop2 = struct.unpack_from('<IIII', h, 20)
        assert 0 <= start < end <= len(pcm) // 2
        diff = len(data) // 2 - start
        struct.pack_into('<IIII', h, 20, start + diff, end + diff, max(0,loop1+diff), max(0,loop2+diff))
        if word(h, 44) & 14:
            struct.pack_into('<H', h, 42, sample_map[word(h,42)])
        data.extend(pcm[2*start:2*end])
        data.extend(bytes(92))
        out['shdr'].append(h)
    out['shdr'].append(inputs['shdr'][-1])
    pdta = b''.join(chunk(tag, b''.join(out[tag])) for tag in SIZES)
    return chunk('RIFF', b'sfbk' + chunk('LIST',info) + chunk('LIST', b'sdta' + chunk('smpl',data)) + chunk('LIST', b'pdta' + pdta))


def main():
    source = SOURCE.read_bytes()
    if hashlib.sha256(source).hexdigest() != SOURCE_HASH:
        sys.exit('Please provide the original MuseScore_General.sf2 0.2 from the source listed in README.md')
    assert source[:4] == b'RIFF' and source[8:12] == b'sfbk'
    lists = {bytes(d[:4]).decode('ascii'): d for tag,d in parts(memoryview(source)[12:]) if tag == 'LIST'}
    pcm = dict(parts(lists['sdta'][4:]))['smpl']
    tables = {}
    for kind, blob in parts(lists['pdta'][4:]):
        length = SIZES[kind]
        assert len(blob) % length == 0
        tables[kind] = [bytes(blob[i:i+length]) for i in range(0,len(blob),length)]
    presets = {(word(h,22),word(h,20)):i for i,h in enumerate(tables['phdr'][:-1])}
    OUT.mkdir(exist_ok=True, parents=True)
    total = 0
    for family in [*range(12),13,14,16]:
        ids = [presets[(0,p)] for p in range(family*8,family*8+8)] if family != 16 else [presets[(128,0)]]
        subsets = {'00': ids[:4], '00b': ids[4:]} if family == 0 else {f'{family:02}': ids}
        for name, group in subsets.items():
            raw = extract(tables,bytes(lists['INFO']),pcm,group)
            file = OUT / f'GM{name}.sf2'
            file.write_bytes(raw)
            total += len(group)
            print(f'{file.name}: {len(group)} presets, {len(raw):,} bytes')
    assert total == 113
    print(f'{total} presets, including one kit.')


if __name__ == '__main__':
    main()
