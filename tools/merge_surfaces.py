"""Fasst die undurchsichtigen Flächen jedes Netzes einer GLB-Datei zu einer zusammen, damit das Spiel sie in einem Zug zeichnet.

Form und Dreiecke bleiben gleich. Der Stoff steht danach als Nummer in UV.x, seine Werte stehen in den `extras` des
gemeinsamen Materials "parts" (fighter.gd liest sie). Aufruf: python tools/merge_surfaces.py DATEI.glb
"""
import json, struct, sys


def merge(path):
    data = open(path, 'rb').read()
    size = struct.unpack('<I', data[12:16])[0]
    doc, blob = json.loads(data[20:20 + size]), data[28 + size:]
    if any(m['name'] == 'parts' for m in doc['materials']):
        return
    out, views, accessors = bytearray(), [], []

    def raw(index):
        a = doc['accessors'][index]
        v = doc['bufferViews'][a['bufferView']]
        assert 'byteStride' not in v and not a.get('byteOffset')
        return a, blob[v.get('byteOffset', 0):][:v['byteLength']]

    def add(chunk, kind, component, count, **more):
        views.append({'buffer': 0, 'byteOffset': len(out), 'byteLength': len(chunk), 'target': 34963 if kind == 'SCALAR' else 34962})
        out.extend(chunk)
        out.extend(b'\0' * (-len(out) % 4))
        accessors.append({'bufferView': len(views) - 1, 'componentType': component, 'count': count, 'type': kind, **more})
        return len(accessors) - 1

    def surface(prims, material):
        place, normal, part, index, count, low, high = b'', b'', b'', [], 0, [], []
        for p in prims:
            a, chunk = raw(p['attributes']['POSITION'])
            place += chunk
            normal += raw(p['attributes']['NORMAL'])[1]
            part += struct.pack('<2f', p['material'], 0.0) * a['count']
            i, chunk = raw(p['indices'])
            index += [count + n for n in struct.unpack('<%d%s' % (i['count'], {5121: 'B', 5123: 'H', 5125: 'I'}[i['componentType']]), chunk)]
            count += a['count']
            low.append(a['min'])
            high.append(a['max'])
        return {'attributes': {
            'POSITION': add(place, 'VEC3', 5126, count, min=[min(c) for c in zip(*low)], max=[max(c) for c in zip(*high)]),
            'NORMAL': add(normal, 'VEC3', 5126, count), 'TEXCOORD_0': add(part, 'VEC2', 5126, count)},
            'indices': add(struct.pack('<%dI' % len(index), *index), 'SCALAR', 5125, len(index)), 'material': material}

    clear = [n for n, m in enumerate(doc['materials']) if m.get('alphaMode', 'OPAQUE') != 'OPAQUE']
    for mesh in doc['meshes']:
        solid = [p for p in mesh['primitives'] if p['material'] not in clear]
        mesh['primitives'] = ([surface(solid, 0)] if solid else []) + [surface([p], 1 + clear.index(p['material'])) for p in mesh['primitives'] if p['material'] in clear]
    parts = []
    for m in doc['materials']:
        look, glow = m['pbrMetallicRoughness'], m.get('extensions', {}).get('KHR_materials_emissive_strength', {}).get('emissiveStrength', 1.0)
        parts.append({'name': m['name'], 'color': look['baseColorFactor'][:3], 'rough': look.get('roughnessFactor', 1.0), 'metal': look.get('metallicFactor', 1.0),
            'glow': [c * glow for c in m.get('emissiveFactor', [0, 0, 0])]})
    doc['materials'] = [{'name': 'parts', 'doubleSided': True, 'extras': {'parts': parts}}] + [doc['materials'][n] for n in clear]
    doc['accessors'], doc['bufferViews'], doc['buffers'] = accessors, views, [{'byteLength': len(out)}]
    for key in ('extensionsUsed', 'extensionsRequired'):
        doc.pop(key, None)
    text = json.dumps(doc, separators=(',', ':')).encode()
    text += b' ' * (-len(text) % 4)
    with open(path, 'wb') as file:
        file.write(struct.pack('<4sII', b'glTF', 2, 28 + len(text) + len(out)) + struct.pack('<I4s', len(text), b'JSON') + text + struct.pack('<I4s', len(out), b'BIN\0') + out)


if __name__ == '__main__':
    merge(sys.argv[1])
