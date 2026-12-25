// Erzeugt die Höhen- und Farbraster sowie die Bauten der Küste.
// Aufruf aus dem Projektordner: node tools/make_coast.mjs
import { writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const xmin = -156;
const xmax = 156;
const zmin = -192;
const zmax = 240;
const roads = [
    [[-16, 63], [-48, 34], [-66, 3], [-69, -34], [-62, -72], [-58, -104], [-28, -141]],
    [[22, 61], [47, 33], [63, 2], [65, -38], [60, -74], [57, -106], [27, -141]],
];
const craters = [[-32, 46, 6], [34, 54, 5], [-9, 33, 7], [24, 21, 5], [89, 39, 8], [-98, 45, 6]];

function smooth(a, b, v) {
    const t = Math.max(0, Math.min(1, (v - a) / (b - a)));
    return t * t * (3 - 2 * t);
}

function distance(x, z, path) {
    let best = Infinity;
    for (let i = 1; i < path.length; i++) {
        const [ax, az] = path[i - 1];
        const [bx, bz] = path[i];
        const dx = bx - ax;
        const dz = bz - az;
        const t = Math.max(0, Math.min(1, ((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz)));
        best = Math.min(best, Math.hypot(x - ax - t * dx, z - az - t * dz));
    }
    return best;
}

function roadDistance(x, z) {
    return Math.min(...roads.map(road => distance(x, z, road)));
}

function shore(x) {
    return 78 + 3 * Math.cos(x * 0.051) + 2.5 * Math.sin(x * 0.027);
}

function height(x, z) {
    const coast = shore(x) - z;
    if (coast < 0) return -5 * smooth(0, 29, -coast) - Math.min(2, -coast * 0.035);
    const beach = 3.0 * smooth(0, 30, coast);
    const rise = 13 * smooth(27, -87, z);
    const inland = 3.5 * smooth(-107, -156, z);
    const ridge = 5.8 * smooth(21, -32, z) * (1 - smooth(-77, -117, z))
        * smooth(6, 25, roadDistance(x, z));
    const dunes = (0.65 * Math.sin(x * 0.17 + z * 0.18) + 0.35 * Math.cos(x * 0.09 - z * 0.22))
        * smooth(10, 25, coast) * (1 - smooth(-3, -58, z));
    const pits = craters.reduce((sum, [cx, cz, r]) => {
        const d = Math.hypot(x - cx, z - cz);
        return sum - 1.15 * (1 - smooth(r * 0.2, r, d));
    }, 0);
    let y = beach + rise + inland + ridge + dunes + pits;
    for (const center of [-62, 60]) {
        const edge = Math.max(Math.abs(x - center) - 19, Math.abs(z + 74) - 16);
        y += (15.8 - y) * (1 - smooth(0, 12, edge));
    }
    return y;
}

function paint(x, z) {
    const coast = shore(x) - z;
    const noise = Math.sin(x * 0.91 + z * 0.33) + Math.cos(x * 0.37 - z * 0.81);
    if (coast < -5) return "b";
    if (coast < 17 + noise * 2) return "s";
    if (roadDistance(x, z) < 4.7 + noise * 0.65) return "d";
    if (craters.some(([cx, cz, r]) => Math.hypot(x - cx, z - cz) < r + noise)) return "m";
    if (z > 20 + noise * 5) return noise < -0.5 ? "d" : "s";
    if (z < -140 && Math.abs(x) < 40) return "a";
    if (z < -31 && z > -112 && roadDistance(x, z) > 20 + noise * 2) return "b";
    return noise < -0.6 ? "h" : "g";
}

const lines = [
    '# Coast Zero – Küste. Erzeugt mit node tools/make_coast.mjs.',
    `bounds ${xmin} ${xmax} ${zmin} ${zmax}`,
    'labels A B C',
    'boatmin 73',
];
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
const box = (...values) => {
    const [x, z, sx, sz, , mat] = values;
    if (mat === 3) sandbagRow(x, z, sx, sz, (cx, cz) => lines.push(`box ${cx} ${cz} 0.5 0.5 0.9 3`));
    else lines.push(`box ${values.join(' ')}`);
};
const roof = (...values) => lines.push(`roof ${values.join(' ')}`);
const vehicle = (...values) => lines.push(`vehicle ${values.join(' ')}`);
const botVehicle = (...values) => lines.push(`botvehicle ${values.join(' ')}`);
const reserveVehicle = (...values) => lines.push(`reservevehicle ${values.join(' ')}`);

for (const [step, key, row] of [[3, 'grid', 'r'], [2, 'paint', 'p']]) {
    const grid = key === 'grid';
    const cols = (xmax - xmin) / step + Number(grid);
    const rows = (zmax - zmin) / step + Number(grid);
    lines.push(grid ? `grid ${xmin} ${zmin} ${step} ${cols} ${rows}` : `paint ${step} ${cols} ${rows}`);
    const offset = grid ? 0 : step / 2;
    for (let j = 0; j < rows; j++) {
        const z = zmin + j * step + offset;
        const values = Array.from({ length: cols }, (_, i) => {
            const x = xmin + i * step + offset;
            return grid ? Math.round(height(x, z) * 10) : paint(x, z);
        });
        lines.push(`${row} ${values.join(grid ? ' ' : '')}`);
    }
}

lines.push(
    '# Träger und Begleitschiff: Deckflächen und Rümpfe sind Teil der Kartenkollision.',
    'deck -32 174 96 28 90 2.8 carrier',
    'deck 43 168 58 16 90 2.8 warship',
);
box(-22, 181, 5, 15, 5.2, 8);
box(-22, 181, 2, 3, 10.5, 7);
// Das Kriegsschiff ist ein Kreuzer (Fahrzeug 8): Seine Aufbauten zeichnet und prüft das Spiel selbst, er fährt mit seinem Deck.
// "fwd" gilt nur beim Angriff vom Meer, "rev" nur beim Angriff vom Festland.
lines.push(
    // Die Boote liegen längsseits, knapp neben der Bordwand und vom Deck aus in Reichweite.
    'fwd reservevehicle 0 -48.4 151 0 18',
    'fwd vehicle 0 -15.6 151 0',
    'fwd vehicle 0 32.6 174 0',
    'fwd vehicle 1 21 54 0',
    'vehicle 8 43 168 -180',
    'fwd reservevehicle 2 -24 201 0 22',
    'fwd reservevehicle 3 -34 210 0 25',
    'rev vehicle 1 -7 -130 180',
    'rev vehicle 1 7 -130 180',
    'rev reservevehicle 2 17 -160 180 22',
    'rev reservevehicle 3 0 -118 180 25',
);
vehicle(5, -23, 134, 0);
vehicle(6, -42, 212, 180);
vehicle(5, 43, 145, 0);
vehicle(6, 43, 191, 0);
lines.push(
    'fwd botvehicle 1 -35 18 180',
    'fwd botvehicle 2 31 -8 180',
    'rev botvehicle 2 40 58 0',
);

lines.push('# Strand. Sperren bleiben zwischen den beiden Auffahrten befahrbar.');
for (let i = 0; i < 32; i++) {
    const x = -139 + i * 9;
    if (Math.abs(x + 17) < 9 || Math.abs(x - 23) < 9) continue;
    box(x, 60 + (i * 13 % 3) * 3, 2.1, 2.1, 1.4, 16);
}
for (const [x, z] of [[-111, 32], [-78, 43], [-42, 46], [4, 50], [38, 44], [82, 45], [114, 35]]) {
    box(x, z, 7, 1.1, 1.05, 3);
    box(x - 3.2, z - 2, 1.1, 4, 1.05, 3);
}
for (const [x, z, w, d] of [[-84, 27, 24, 1.8], [-21, 24, 21, 2], [15, 25, 16, 2], [102, 27, 25, 1.8]]) {
    box(x, z, w, d, 1.7, 7);
}
box(-17, 15, 8, 5, 3.0, 10);
box(20, 12, 9, 6, 3.4, 10);
box(2, 18, 5, 1, 1.05, 3);
box(-54, 19, 3, 3, 1.5, 4);
box(52, 11, 3, 4, 1.8, 4);
for (const [center, sign] of [[-62, -1], [60, 1]]) {
    const z = -74;
    // Zwei Durchgänge je Anlage; die Decke liegt über der freien Innenfläche.
    for (const side of [-1, 1]) {
        box(center + side * 13, z, 1.6, 19, 4.0, 7);
        box(center + side * 8, z - 9, 10.5, 1.6, 4.0, 7);
        box(center + side * 9.5, z + 9, 8, 1.6, 4.0, 7);
    }
    roof(center, z, 28, 21, 0.8, 7, 3.9);
    box(center + sign * 9, z + 1, 4, 1.0, 1.1, 3);
    box(center - sign * 9, z - 3, 3, 1.0, 1.1, 3);
    box(center + sign * 8, z + 16, 6, 1.2, 1.0, 3);
    botVehicle(5, center, z + 4, 180);
    botVehicle(6, center + sign * 14, z + 17, 180);
}
for (const [a, b] of [[-151, -83], [-49, 48], [80, 156]]) {
    for (let x = a; x < b; x += 8) {
        box(x, -46 + 2 * Math.sin(x * 0.2), 8.5, 4 + Math.abs(x % 3), 3.5, 4);
    }
}
// MG-Stellungen wie auf der Insel: niedriger Sandsackbogen zur Blickrichtung (hier zur See), hinten offen.
for (const [x, z] of [[-11, 35], [-53, -58], [51, -58]]) {
    for (let k = -11; k <= 11; k++) {
        const a = (180 + k * 9) * Math.PI / 180;
        lines.push(`box ${(x - Math.sin(a) * 1.9).toFixed(2)} ${(z - Math.cos(a) * 1.9).toFixed(2)} 0.5 0.5 0.9 3`);
    }
    botVehicle(7, x, z, 180);
}
for (let i = 0; i < 32; i++) {
    const x = (i * 97 % 287) - 144;
    const z = -16 - (i * 31 % 104);
    if (roadDistance(x, z) > 9 && [60, -62].every(cx => Math.hypot(x - cx, z + 74) > 24)) {
        box(x, z, 0.52, 0.52, 5, 5);
    }
}

lines.push('# Rote Basis. Von hier rückt die Garnison nach. Kein Einnahmeziel.');
for (const x of [-33, 33]) {
    box(x, -153, 17, 12, 5.5, 8);
    box(x, -134, 19, 1.6, 2.8, 7);
    box(x * 1.48, -158, 1.6, 49, 3.2, 7);
}
box(0, -174, 28, 12, 6, 8);
box(0, -185, 98, 1.6, 3.2, 7);
for (const x of [-17, 17]) {
    for (const dx of [-1.6, 1.6]) {
        for (const dz of [-1.6, 1.6]) box(x + dx, -137 + dz, 0.5, 0.5, 5, 1);
    }
    lines.push(`prop tower ${x} -137 1`);
}

// Erst der Strand, dann beide Bunker in beliebiger Reihenfolge.
lines.push('sections 1 2 2', 'obj 0 0 21 15 Strandkopf', 'obj 1 -62 -74 15 Westbunker', 'obj 2 60 -74 15 Ostbunker');
// Die Plätze gehen der Reihe nach an die Spieler: je zwei auf den Träger, einer aufs Kriegsschiff.
const carrierSpots = [[-43, 153, 90], [-40, 147, 90], [-21, 150, -90], [-24, 145, -90], [-40, 159, 90], [-23, 160, -90]];
const warshipSpots = [[37, 160, 90], [41, 158, 90], [37, 182, 90]];
warshipSpots.forEach((spot, i) => {
    for (const own of carrierSpots.slice(i * 2, i * 2 + 2)) lines.push(`spawn 0 ${own.join(' ')}`);
    lines.push(`spawn 0 ${spot.join(' ')} Kriegsschiff`);
});
lines.push('spawn 1 -62 -74 0', 'spawn 2 60 -74 0');
const guards = [
    [[0, 21], [-10, 19], [6, 15], [9, 28], [-7, 28], [0, 11], [-8, 11], [10, 22]],
    [[-62, -76], [-61, -70], [-66, -76], [-58, -75], [-68, -69], [-55, -78], [-65, -81], [-57, -67]],
    [[60, -76], [61, -70], [56, -75], [65, -76], [54, -78], [66, -71], [55, -68], [62, -82]],
];
guards.forEach((posts, stage) => {
    for (const [x, z] of posts) lines.push(`guard ${stage} ${x} ${z} 180`);
    for (const x of [-12, 0, 12]) lines.push(`botspawn ${stage} ${x} ${-150 - stage * 4}`);
});

lines.push('# Gegenrichtung: Angriff aus der roten Basis, Nachschub der Verteidiger von der Seeseite.');
for (const [x, z] of [[-10, -150], [0, -150], [10, -150], [-5, -156], [5, -156], [0, -144], [-10, -144], [10, -144]]) {
    lines.push(`rev spawn 2 ${x} ${z} 180`);
}
[
    [[-17, 66], [0.5, 70], [23, 66]],
    [[-25, -5], [-46, 5], [-10, -5]],
    [[25, -5], [46, 5], [10, -5]],
].forEach((spots, goal) => {
    for (const [x, z] of spots) lines.push(`rev botspawn ${goal} ${x} ${z}`);
});

writeFileSync(new URL('../client/level/coast.txt', import.meta.url), lines.join('\n') + '\n');
// Begehbare Gebäude, Kulisse und Büsche wie auf der Insel (tools/rooms.py, clutter.py, bushes.py, nur Python-Standardbibliothek)
for (const tool of ['rooms.py', 'clutter.py', 'bushes.py']) {
  execFileSync('python3', [fileURLToPath(new URL(tool, import.meta.url)), fileURLToPath(new URL('../client/level/coast.txt', import.meta.url))], { stdio: 'inherit' });
}
