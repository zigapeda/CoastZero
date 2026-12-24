// Erzeugt die Map "Letztes Signal": eine Spirale um ein Felsmassiv.
// Start unten links, hinauf nach oben links, hinüber nach oben rechts, hinab zum Silo unten rechts.
// Aufruf aus dem Projektordner: node tools/make_silo.mjs
import { writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const xmin = -88, xmax = 88, zmin = -108, zmax = 108;
const cell = 4;
const paintCell = 2;
/// Steiler geht es nicht zu Fuß (Höhenmeter je Meter).
const climb = 0.9;
const base = 1.2;
const plateau = 28;
const cliff = 8;
const bunkerX = 52, gateZ = 14;

// x, z, halbe Breite des begehbaren Wegs
const corners = [
    [-52, 86, 14], [-50, 40, 14], [-54, -10, 11], [-48, -52, 14], [-20, -74, 14],
    [8, -77, 18], [36, -68, 14], [52, -38, 12], [52, gateZ, 14],
];

function smooth(a, b, v) {
    const t = Math.max(0, Math.min(1, (v - a) / (b - a)));
    return t * t * (3 - 2 * t);
}

/// Catmull-Rom durch die Eckpunkte, dazu die Weglänge ab Start.
const route = [];
for (let i = 0; i < corners.length - 1; i++) {
    const p = [corners[Math.max(0, i - 1)], corners[i], corners[i + 1], corners[Math.min(corners.length - 1, i + 2)]];
    for (let k = 0; k < 12; k++) {
        const t = k / 12;
        route.push([0, 1, 2].map(a => 0.5 * (2 * p[1][a] + (p[2][a] - p[0][a]) * t
            + (2 * p[0][a] - 5 * p[1][a] + 4 * p[2][a] - p[3][a]) * t * t
            + (3 * p[1][a] - p[0][a] - 3 * p[2][a] + p[3][a]) * t * t * t)));
    }
}
route.push(corners.at(-1));
let length = 0;
route.forEach((p, i) => {
    if (i > 0) length += Math.hypot(p[0] - route[i - 1][0], p[1] - route[i - 1][1]);
    p.push(length);
});

/// Abstand zur Wegmitte, halbe Wegbreite und Weghöhe an der nächsten Stelle.
function nearest(x, z) {
    let best = { d: Infinity };
    for (let i = 1; i < route.length; i++) {
        const [ax, az, aw, as] = route[i - 1];
        const [bx, bz, bw, bs] = route[i];
        const dx = bx - ax, dz = bz - az;
        const t = Math.max(0, Math.min(1, ((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz)));
        const d = Math.hypot(x - ax - t * dx, z - az - t * dz);
        if (d < best.d) {
            const s = as + (bs - as) * t;
            const rise = Math.max(0, Math.min(1, (s - 22) / (length - 22 - 14)));
            best = { d, w: aw + (bw - aw) * t, y: base + (plateau - base) * rise };
        }
    }
    return best;
}

function massif(x, z) {
    return 26 + 14 * smooth(-35, 30, x) * smooth(36, 16, z)
        + 1.3 * Math.sin(x * 0.21 + z * 0.13) + 1.1 * Math.cos(x * 0.11 - z * 0.24);
}

function inBunker(x, z) {
    return z >= gateZ - 2 && z < 94 && Math.abs(x - bunkerX) < 31;
}

function height(x, z) {
    if (inBunker(x, z)) return plateau;
    const { d, w, y } = nearest(x, z);
    const t = Math.max(0, Math.min(1, (d - w) / cliff));
    return y + (massif(x, z) - y) * t;
}

const nx = (xmax - xmin) / cell + 1, nz = (zmax - zmin) / cell + 1;
const grid = [];
for (let j = 0; j < nz; j++) {
    grid.push(Array.from({ length: nx }, (_, i) => Math.round(height(xmin + i * cell, zmin + j * cell) * 10)));
}

/// Steigung des Rasterdreiecks, wie in level.rs.
function slope(x, z) {
    const fx = (x - xmin) / cell, fz = (z - zmin) / cell;
    const i = Math.min(Math.floor(fx), nx - 2), j = Math.min(Math.floor(fz), nz - 2);
    const [a, b, c, d] = [grid[j][i], grid[j][i + 1], grid[j + 1][i], grid[j + 1][i + 1]];
    const [gx, gz] = fx - i + fz - j <= 1 ? [b - a, c - a] : [d - c, d - b];
    return Math.hypot(gx, gz) / 10 / cell;
}

const lines = [
    '# Letztes Signal – erzeugt von tools/make_silo.mjs, nicht von Hand ändern.',
    'modes ordered', 'defenders all', 'counterattacks off',
    `climb ${climb}`,
    `bounds ${xmin} ${xmax} ${zmin} ${zmax}`,
    `grid ${xmin} ${zmin} ${cell} ${nx} ${nz}`,
    ...grid.map(row => 'r ' + row.join(' ')),
];
const px = (xmax - xmin) / paintCell, pz = (zmax - zmin) / paintCell;
lines.push(`paint ${paintCell} ${px} ${pz}`);
for (let j = 0; j < pz; j++) {
    let row = '';
    for (let i = 0; i < px; i++) {
        const x = xmin + (i + 0.5) * paintCell, z = zmin + (j + 0.5) * paintCell;
        const { d } = nearest(x, z);
        const patch = Math.sin(x * 0.31 + 2 * Math.cos(z * 0.17)) + Math.cos(z * 0.27);
        if (inBunker(x, z)) row += 'a';
        else if (slope(x, z) > climb) row += 'r';
        else if (d < 3.6) row += 'e';
        else row += patch > 0.5 ? 'h' : 'g';
    }
    lines.push('p ' + row);
}

// Sandsäcke als schmale Reihe halber Würfel (0,5 m, 0,9 m hoch), lückenlos entlang der längeren Seite; man springt darüber.
const SANDBAG_CUBE = 0.5;
const round2 = v => Math.round(v * 100) / 100;
function sandbagRow(x, z, sx, sz, push) {
    const length = Math.max(sx, sz);
    const count = Math.max(1, Math.ceil(length / SANDBAG_CUBE));
    for (let i = 0; i < count; i++) {
        const u = (i + 0.5) * length / count - length / 2;
        push(sx >= sz ? round2(x + u) : x, sx >= sz ? z : round2(z + u));
    }
}
const box = (x, z, sx, sz, h, mat) => {
    if (mat === SANDBAG) sandbagRow(x, z, sx, sz, (cx, cz) => lines.push(`box ${cx} ${cz} 0.5 0.5 0.9 ${mat}`));
    else lines.push(`box ${x} ${z} ${sx} ${sz} ${h} ${mat}`);
};
const [SANDBAG, BOULDER, TREE, WALL, HUT, STEEL, HEDGEHOG] = [3, 4, 5, 7, 8, 11, 16];
const dish = (x, z, turn) => {
    box(x, z, 5, 5, 2, STEEL);
    lines.push(`prop dish ${x} ${z} ${turn}`);
};

lines.push('# Talposten');
box(-60, 48, 6, 8, 4, HUT);
for (const [x, z] of [[-54, 45], [-45, 42], [-49, 31]]) box(x, z, 5, 1.3, 1.2, SANDBAG);
for (const [x, z] of [[-50, 53], [-46, 51], [-42, 54]]) box(x, z, 1.7, 1.7, 1.3, HEDGEHOG);
box(-59, 66, 3, 3, 1.8, BOULDER);
box(-44, 68, 3.5, 3, 1.8, BOULDER);

lines.push('# Aufstieg nach Norden');
for (const [x, z] of [[-57, 20], [-47, 10], [-59, -4], [-49, -14], [-58, -27]]) box(x, z, 3.2, 3, 1.9, BOULDER);
for (const [x, z] of [[-49, 22], [-54, 2], [-50, -30]]) box(x, z, 4, 1.3, 1.2, SANDBAG);

lines.push('# Nordkehre');
for (const [x, z] of [[-53, -46], [-43, -44]]) box(x, z, 5, 1.3, 1.2, SANDBAG);
box(-55, -60, 3, 3, 2, BOULDER);
box(-36, -56, 3, 3, 2, BOULDER);
box(-31, -73, 1.3, 5, 1.2, SANDBAG);
box(-24, -65, 3, 3, 1.9, BOULDER);

lines.push('# Antennenfeld');
dish(-6, -88, 1);
dish(20, -89, -1);
dish(12, -65, 2);
box(-2, -68, 1.3, 5, 1.2, SANDBAG);
box(3, -81, 1.3, 5, 1.2, SANDBAG);
box(24, -76, 6, 5, 3.6, HUT);

lines.push('# Abstieg zum Silo');
box(38, -62, 3, 3, 1.9, BOULDER);
box(50, -48, 4, 1.3, 1.2, SANDBAG);
box(57, -36, 3, 3, 1.9, BOULDER);
box(46, -29, 3, 3, 1.9, BOULDER);
box(54, -18, 4, 1.3, 1.2, SANDBAG);
for (const x of [43, 47, 57, 61]) box(x, -5, 1.7, 1.7, 1.3, HEDGEHOG);
for (const x of [45, 59]) box(x, 4, 5, 1.3, 1.2, SANDBAG);

lines.push('# Bunker mit zwei Passagen und hoher Silokammer');
for (const s of [-1, 1]) {
    box(bunkerX + s * 17.25, gateZ, 18.5, 5, 9, STEEL);
    box(bunkerX + s * 25, gateZ + 38, 3, 76, 9, STEEL);
    box(bunkerX + s * 25, gateZ + 64, 3, 24, 26, STEEL);
}
const roof = (z, depth, clearance) => lines.push(`roof ${bunkerX} ${z} 53 ${depth} 2 ${WALL} ${clearance}`);
roof(gateZ + 25, 53, 7);
roof(gateZ + 64, 25, 26);
lines.push(`roof ${bunkerX} ${gateZ + 52.5} 47 1.5 17 ${STEEL} 9`);
box(bunkerX + 6, gateZ + 18, 3, 13, 7, STEEL);
box(bunkerX - 8, gateZ + 23, 3, 12, 7, STEEL);
box(bunkerX, gateZ + 10, 5, 3, 2, STEEL);
box(bunkerX - 16, gateZ + 35, 5, 3, 2, STEEL);
box(bunkerX - 7, gateZ + 44, 4, 2, 1.3, STEEL);
box(bunkerX + 8, gateZ + 45, 4, 2, 1.3, STEEL);
// Vorwärts bleibt die Silokammer zu; in Gegenrichtung ist sie die Basis mit zwei Ausgängen und Sichtschutz.
lines.push(`fwd box ${bunkerX} ${gateZ + 51} 48 3 1.4 ${STEEL}`);
lines.push(`rev box ${bunkerX} ${gateZ + 51} 33 3 3 ${STEEL}`);
box(bunkerX, gateZ + 75, 53, 4, 26, STEEL);
box(bunkerX, gateZ + 63, 7, 7, 2, STEEL);
lines.push(`prop morgenstern ${bunkerX} ${gateZ + 63} 0`);

lines.push('# Bäume auf dem Massiv, außer Reichweite');
for (let i = 0; i < 260; i++) {
    const x = xmin + 4 + (i * 61.8) % (xmax - xmin - 8), z = zmin + 4 + (i * 37.3) % (zmax - zmin - 8);
    const { d, w } = nearest(x, z);
    if (d > w + cliff + 3 && slope(x, z) < 0.6 && !(z > gateZ - 6 && Math.abs(x - bunkerX) < 35) && i % 3 === 0) {
        box(x.toFixed(1), z.toFixed(1), 0.5, 0.5, 5, TREE);
    }
}

lines.push('# Ziele');
for (const [x, z] of [[-57, 86], [-52, 89], [-47, 86]]) lines.push(`spawn 0 ${x} ${z} 0`);
// Ziel, Einstieg danach (Blick zum nächsten Ziel), Posten mit Blick auf die Angreifer, Nachschub
const stages = [
    ['Talposten', -50, 38, 10, null, 180, [[-57, 37], [-43, 38], [-50, 41], [-48, 34]], [[-55, -8], [-52, -10]]],
    ['Nordkehre', -46, -54, 10, -90, 180, [[-52, -49], [-42, -48], [-48, -56], [-41, -57]], [[-15, -78], [-15, -73]]],
    ['Antennenfeld', 8, -76, 12, -90, 90, [[1, -79], [2, -72], [8, -82], [14, -76]], [[48, -44], [53, -44]]],
    ['Bunkertor', bunkerX, 9, 9, 180, 0, [[48, 7], [56, 7], [48, 10], [56, 10]], [[38, 36], [34, 36]]],
    ['Leitstand', bunkerX, 54, 9, 180, 0, [[48, 56], [56, 56], [52, 51], [57, 51]], [[72, 61], [68, 61]]],
];
stages.forEach(([name, x, z, r, spawnYaw, yaw, guards, reserve], k) => {
    lines.push(`obj ${k} ${x} ${z} ${r} ${name}`);
    if (spawnYaw !== null) lines.push(`spawn ${k} ${x} ${z} ${spawnYaw}`);
    for (const [gx, gz] of guards) lines.push(`guard ${k} ${gx} ${gz} ${yaw}`);
    for (const [bx, bz] of reserve) lines.push(`botspawn ${k} ${bx} ${bz}`);
});

lines.push('# Gegenrichtung: aus der Silokammer hinunter ins Tal, Nachschub der Verteidiger von der Talseite.');
for (const [x, z] of [[-9, 71], [-6, 71], [-3, 71], [0, 71], [3, 71], [6, 71], [9, 71], [12, 71]]) lines.push(`rev spawn 4 ${bunkerX + x} ${gateZ + z} 0`);
[
    [[-54, 72], [-50, 74]],
    [[-55, -8], [-52, -10]],
    [[-15, -78], [-15, -73]],
    [[48, -44], [53, -44]],
    [[44, 20], [62, 20]],
].forEach((spots, k) => spots.forEach(([x, z]) => lines.push(`rev botspawn ${k} ${x} ${z}`)));

lines.push('# MG der Verteidiger hinter vorhandenen Sandsackreihen: Nordkehre, Antennenfeld, Bunkertor');
for (const [x, z, yaw] of [[-43, -45.6, 180], [-0.4, -68, 90], [45, 5.6, 0]]) lines.push(`botvehicle 7 ${x} ${z} ${yaw}`);

writeFileSync(new URL('../client/level/silo.txt', import.meta.url), lines.join('\n') + '\n');
// Begehbare Gebäude, Kulisse und Büsche wie auf der Insel (tools/rooms.py, clutter.py, bushes.py, nur Python-Standardbibliothek)
for (const tool of ['rooms.py', 'clutter.py', 'bushes.py']) {
  execFileSync('python3', [fileURLToPath(new URL(tool, import.meta.url)), fileURLToPath(new URL('../client/level/silo.txt', import.meta.url))], { stdio: 'inherit' });
}
